import '../../assets/stylesheets/administrate/application.scss';
import '../dashboard/assets/scss/super_admin/index.scss';

const initializeAccountSuspensionForm = () => {
  const form = document.querySelector('[data-account-suspension-form]');
  if (!form) return;

  const status = form.querySelector('[data-account-status-select]');
  const fields = form.querySelector('[data-account-suspension-fields]');
  if (!status || !fields) return;

  const category = fields.querySelector('[data-suspension-category]');
  const reason = fields.querySelector('[data-suspension-reason]');
  const controls = [category, reason];
  const originalStatus = form.dataset.originalStatus;
  const hasHistory = form.dataset.hasSuspensionHistory === 'true';

  const updateFields = () => {
    const isSuspended = status.value === 'suspended';
    const hasEnteredDetails = controls.some(
      control => control.value.trim().length > 0
    );
    const detailsRequired =
      isSuspended &&
      (originalStatus === 'active' || hasHistory || hasEnteredDetails);

    fields.classList.toggle('hidden', !isSuspended);
    controls.forEach(control => {
      control.disabled = !isSuspended;
      control.required = detailsRequired;
    });
  };

  status.addEventListener('change', updateFields);
  controls.forEach(control => control.addEventListener('input', updateFields));
  updateFields();
};

document.addEventListener('DOMContentLoaded', initializeAccountSuspensionForm);


const initializeSecretFields = () => {
  document.querySelectorAll('.cell-data__secret-field').forEach(field => {
    const text = field.querySelector('[data-secret-masked]');
    if (text && text.dataset.secretMasked === 'true') {
      const length = field.dataset.secretText?.length || 10;
      text.textContent = '•'.repeat(length);
    }
  });

  document.addEventListener('click', event => {
    const toggle = event.target.closest('[data-secret-toggler]');
    if (toggle) {
      event.preventDefault();
      event.stopPropagation();

      const field = toggle.closest('.cell-data__secret-field');
      const text = field?.querySelector('[data-secret-masked]');
      if (!field || !text) return;

      const icon = toggle.querySelector('svg use');
      if (text.dataset.secretMasked === 'false') {
        text.textContent = '•'.repeat(field.dataset.secretText?.length || 10);
        text.dataset.secretMasked = 'true';
        icon?.setAttribute('href', '#eye-show');
        icon?.setAttribute('xlink:href', '#eye-show');
      } else {
        text.textContent = field.dataset.secretText || '';
        text.dataset.secretMasked = 'false';
        icon?.setAttribute('href', '#eye-hide');
        icon?.setAttribute('xlink:href', '#eye-hide');
      }
      return;
    }

    const copy = event.target.closest('[data-secret-copier]');
    if (copy) {
      event.preventDefault();
      event.stopPropagation();
      const field = copy.closest('.cell-data__secret-field');
      if (field && navigator.clipboard?.writeText) {
        navigator.clipboard.writeText(field.dataset.secretText || '');
      }
    }
  });
};

document.addEventListener('DOMContentLoaded', initializeSecretFields);
