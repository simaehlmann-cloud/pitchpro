/* PpStore - Brücke zu PpStore.swift. Jede Funktion liefert ein Promise. */
var exec = require('cordova/exec');

function call(action) {
    return new Promise(function (resolve, reject) {
        exec(resolve, reject, 'PpStore', action, []);
    });
}

module.exports = {
    status: function () { return call('status'); },
    price: function () { return call('price'); },
    buy: function () { return call('buy'); },
    restore: function () { return call('restore'); }
};
