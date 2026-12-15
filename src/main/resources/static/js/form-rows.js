document.querySelectorAll('[data-rows]').forEach(function (box) {
    var name = box.dataset.rows;
    var template = box.querySelector('template[data-row-template]');
    var addButton = box.querySelector('[data-add-row]');
    var indexPattern = new RegExp('^' + name + '\\[\\d+]');

    function rows() {
        return box.querySelectorAll('[data-row]');
    }

    // Spring binds photos[0], photos[1] ... in order, so the indexes must stay without gaps
    function renumber() {
        rows().forEach(function (row, index) {
            row.querySelectorAll('[name]').forEach(function (input) {
                input.name = input.name.replace(indexPattern, name + '[' + index + ']');
            });
        });
    }

    addButton.addEventListener('click', function () {
        var row = template.content.firstElementChild.cloneNode(true);
        addButton.before(row);
        renumber();
        row.querySelector('input').focus();
    });

    box.addEventListener('click', function (event) {
        var button = event.target.closest('[data-remove-row]');
        if (button) {
            button.closest('[data-row]').remove();
            renumber();
        }
    });
});
