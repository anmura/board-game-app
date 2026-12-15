document.querySelectorAll('[data-clear-choice]').forEach(function (button) {
    var radios = button.closest('fieldset').querySelectorAll('input[type=radio]');

    function updateVisibility() {
        button.hidden = !Array.prototype.some.call(radios, function (radio) {
            return radio.checked;
        });
    }

    radios.forEach(function (radio) {
        radio.addEventListener('change', updateVisibility);
    });
    button.addEventListener('click', function () {
        radios.forEach(function (radio) {
            radio.checked = false;
        });
        updateVisibility();
    });
});
