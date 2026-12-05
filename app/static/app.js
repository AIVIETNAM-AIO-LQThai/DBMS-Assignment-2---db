// Folio desk: table sorting, confirmation dialog, the dynamic transaction form and client-side checks.
// The database still validates everything; these checks only catch obvious mistakes before a round trip.
(function () {
  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));
  const fmt = (n) => Number(n).toLocaleString('en-US', { maximumFractionDigits: 0 });

  // ---------------------------------------------------------------- sortable tables
  $$('table.sortable').forEach((table) => {
    $$('th', table).forEach((th, col) => {
      if (th.classList.contains('nosort')) return;
      th.tabIndex = 0;
      const sort = () => {
        const dir = th.dataset.dir === 'asc' ? 'desc' : 'asc';
        $$('th', table).forEach((h) => { delete h.dataset.dir; h.removeAttribute('aria-sort'); });
        th.dataset.dir = dir;
        th.setAttribute('aria-sort', dir === 'asc' ? 'ascending' : 'descending');
        const rows = $$('tbody tr', table).filter((r) => r.cells.length > 1);
        const key = (r) => {
          const c = r.cells[col];
          const v = c.dataset.v !== undefined ? c.dataset.v : c.textContent.trim().toLowerCase();
          return th.dataset.type === 'num' ? parseFloat(v) || 0 : v;
        };
        rows.sort((a, b) => (key(a) > key(b) ? 1 : key(a) < key(b) ? -1 : 0) * (dir === 'asc' ? 1 : -1));
        rows.forEach((r) => table.tBodies[0].appendChild(r));
      };
      th.addEventListener('click', sort);
      th.addEventListener('keydown', (e) => { if (e.key === 'Enter') sort(); });
    });
  });

  // ---------------------------------------------------------------- confirm dialog for void / delete
  const dlg = $('#confirm');
  $$('[data-confirm]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const kind = btn.dataset.confirm;
      $('#confirm-form').action = btn.dataset.action;
      $('#confirm-title').textContent = (kind === 'void' ? 'Void transaction ' : 'Delete transaction ') + btn.dataset.id + '?';
      $('#confirm-text').textContent = kind === 'void'
        ? 'The line stays on the folio, marked VOIDED, and stops counting in the balance. Its tax lines are voided with it. A void is only allowed before Night Audit closes that day.'
        : 'Only a PENDING line (planned for a future date) can be deleted. It disappears together with its pending tax lines.';
      $('#confirm-reason-wrap').hidden = kind !== 'void';
      $('#confirm-ok').textContent = kind === 'void' ? 'Void it' : 'Delete it';
      dlg.showModal();
    });
  });

  // ---------------------------------------------------------------- list filters: date order
  const filters = $('#filters');
  if (filters) {
    filters.addEventListener('submit', (e) => {
      const from = filters.date_from.value, to = filters.date_to.value, err = $('#filter-error');
      if (from && to && to < from) {
        e.preventDefault();
        err.textContent = 'The "to" date is before the "from" date.';
        err.hidden = false;
      }
    });
  }

  // ---------------------------------------------------------------- new transaction form
  const form = $('#tx-form');
  if (form) {
    const data = JSON.parse($('#form-data').textContent);
    const biz = form.dataset.businessDate;
    const typeNow = () => (form.querySelector('input[name=type]:checked') || {}).value;
    const folioOpt = () => form.folio.selectedOptions[0];

    function showFields() {
      const t = typeNow();
      $$('[data-for]', form).forEach((el) => { el.hidden = !el.dataset.for.split(' ').includes(t); });
      $$('[data-req-for]', form).forEach((el) => { el.hidden = !el.dataset.reqFor.split(' ').includes(t); });
      $('#amount-hint').textContent = {
        ROOM_CHARGE: 'Leave empty to use the rate plan price for that night.',
        ADJUSTMENT: 'Negative for a discount, positive for an extra charge.',
        PAYMENT: 'Whole VND.', REFUND: 'Cannot exceed what is left of the payment.',
      }[t] || '';
      fillParents();
      lateCheck();
    }

    function fillSegments() {
      const sel = form.segment, opt = folioOpt(), keep = sel.value;
      sel.innerHTML = '';
      const res = opt && opt.dataset.res;
      const segs = data.segments.filter((s) => String(s.ReservationID) === res);
      sel.add(new Option(res ? (segs.length ? 'Choose…' : 'This booking has no segments') : 'Choose a reservation folio first', ''));
      segs.forEach((s) => sel.add(new Option(
        `Room ${s.RoomLineNo}, segment ${s.SegmentNo}: ${s.TypeCode} on ${s.PlanCode}, nights ${s.StartDate} to ${s.EndDate}`,
        `${s.RoomLineNo}-${s.SegmentNo}`)));
      sel.value = keep;
      const f = data.folios.find((x) => String(x.FolioID) === form.folio.value);
      $('#folio-info').textContent = f
        ? (f.FolioKind === 'HOUSE' ? 'House account (no booking).' : `Booking ${f.ConfirmationCode}: ${f.ArrivalDate} to ${f.DepartureDate}, ${f.ResStatus}.`)
        : '';
    }

    function fillParents() {
      const t = typeNow(), sel = form.parent, keep = sel.value;
      const wanted = { TAX: ['ROOM_CHARGE', 'ITEM_CHARGE'], REFUND: ['PAYMENT'], ADJUSTMENT: ['ROOM_CHARGE', 'ITEM_CHARGE', 'TAX'] }[t] || [];
      sel.innerHTML = '';
      const list = data.parents.filter((p) => String(p.FolioID) === form.folio.value && wanted.includes(p.TransactionType));
      sel.add(new Option(form.folio.value ? (list.length ? 'Choose…' : 'No suitable line on this folio') : 'Choose the folio first', ''));
      list.forEach((p) => sel.add(new Option(`#${p.TransactionID} ${p.TransactionType.replace('_', ' ').toLowerCase()} · ${p.Label || ''} · ${fmt(p.Amount)} (${p.ServiceDate})`, p.TransactionID)));
      sel.value = keep;
      $('#parent-hint').textContent = { TAX: 'The charge to tax.', REFUND: 'The payment being returned.', ADJUSTMENT: 'The line being corrected.' }[t] || '';
    }

    function itemTotal() {
      const o = form.item.selectedOptions[0], q = parseInt(form.quantity.value, 10);
      $('#item-total').textContent = o && o.value && q > 0 ? `= ${fmt(o.dataset.price * q)} VND before tax` +
        (o.dataset.stock !== '' ? ` · ${o.dataset.stock} in stock` : '') : '';
    }

    function lateCheck() {
      const d = form.service_date.value, t = typeNow();
      $('#late-wrap').hidden = !(d && d < biz && t !== 'TAX');
    }

    form.addEventListener('change', (e) => {
      if (e.target.name === 'type') showFields();
      if (e.target.name === 'folio') { fillSegments(); fillParents(); }
      if (e.target.name === 'item' || e.target.name === 'quantity') itemTotal();
      if (e.target.name === 'service_date') lateCheck();
    });
    form.quantity.addEventListener('input', itemTotal);

    form.addEventListener('submit', (e) => {
      const t = typeNow(), errs = [];
      const amt = form.amount.value.replace(/[,\s]/g, '').replace(/^(-?\d{1,3}(\.\d{3})+)$/, (m) => m.replace(/\./g, ''));
      if (!t) errs.push('Choose a transaction type.');
      if (!form.folio.value) errs.push('Choose the folio to post to.');
      if (t !== 'TAX' && !form.service_date.value) errs.push('The service date is required.');
      if (t === 'ROOM_CHARGE' && !form.segment.value) errs.push('Choose the booked room and segment.');
      if (t === 'ITEM_CHARGE') {
        if (!form.item.value) errs.push('Choose the item or service.');
        const q = Number(form.quantity.value);
        if (!Number.isInteger(q) || q < 1 || q > 100) errs.push('Quantity must be a whole number from 1 to 100.');
      }
      if (t === 'TAX' && !form.tax.value) errs.push('Choose the tax.');
      if (['TAX', 'REFUND', 'ADJUSTMENT'].includes(t) && !form.parent.value) errs.push('Choose the related transaction.');
      if (['PAYMENT', 'REFUND', 'ADJUSTMENT'].includes(t) && amt === '') errs.push('The amount is required.');
      if (amt !== '' && !/^-?\d+$/.test(amt)) errs.push('The amount must be whole VND, digits only (separators are fine).');
      if (['PAYMENT', 'REFUND'].includes(t)) {
        if (!form.method.value) errs.push('Choose the payment method.');
        if (form.method.value && form.method.value !== 'CASH' && !form.reference.value.trim()) errs.push('Give the terminal, bank or wallet reference for a non-cash payment.');
      }
      if (t === 'ADJUSTMENT' && form.reason.value.trim().length < 5) errs.push('Give a reason of at least 5 characters.');
      if (!$('#late-wrap').hidden && !form.late_reason.value.trim()) errs.push('This date is before the business date: give a late-entry reason.');
      const box = $('#form-error');
      if (errs.length) {
        e.preventDefault();
        box.innerHTML = errs.map((x) => `<span>${x}</span>`).join('');
        box.hidden = false;
        box.scrollIntoView({ block: 'center' });
      }
    });

    fillSegments(); showFields(); itemTotal();
  }

  // ---------------------------------------------------------------- edit form: amounts and quantity
  const edit = $('#edit-form');
  if (edit) {
    edit.addEventListener('submit', (e) => {
      if (e.submitter && e.submitter.value === 'post') return;
      const errs = [];
      if (edit.quantity) {
        const q = Number(edit.quantity.value);
        if (!Number.isInteger(q) || q < 1 || q > 100) errs.push('Quantity must be a whole number from 1 to 100.');
      }
      const amt = edit.amount.value.replace(/[,\s]/g, '');
      if (!edit.amount.readOnly && !/^-?\d+$/.test(amt)) errs.push('The amount must be whole VND.');
      const box = $('#form-error');
      if (errs.length) { e.preventDefault(); box.innerHTML = errs.map((x) => `<span>${x}</span>`).join(''); box.hidden = false; }
    });
  }

  // ---------------------------------------------------------------- quote form: room types of the plan's property
  const quote = $('#quote-form');
  if (quote) {
    const sync = () => {
      const prop = quote.plan.selectedOptions[0].dataset.property;
      let first = null;
      Array.from(quote.type.options).forEach((o) => {
        const ok = o.dataset.property === prop;
        o.hidden = !ok; o.disabled = !ok;
        if (ok && !first) first = o;
      });
      if (quote.type.selectedOptions[0].disabled && first) quote.type.value = first.value;
    };
    quote.plan.addEventListener('change', sync);
    sync();
  }
})();
