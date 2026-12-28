// SPDX-License-Identifier: GPL-3.0-or-later
'use strict';
imports.gi.versions.Calendar = '1.0';
const { Calendar, GLib } = imports.gi;
function check(ok, label) {
    if (!ok) throw new Error(label);
    print(label + ' passed');
}
const civil = Calendar.CalendarSystem.new('gregorian');
check(civil !== null && civil.get_id() === 'gregorian', 'Calendar provider');
check(civil.add_days_parts(2024, 2, 28, 1).deep_unpack().join('/') === '2024/2/29', 'Leap day');
check(civil.add_days_parts(2024, 12, 31, 1).deep_unpack().join('/') === '2025/1/1', 'Year boundary');
check(Calendar.date_weekday(2026, 8, 8) === 6, 'Weekday');
const grid = civil.build_grid(2026, 8, 8, 2026, 8, 8, 1).deep_unpack();
check(grid.length === 42 && grid.filter(c => c[9]).length === 1, 'Calendar selection grid');
const [state, start, end] = Calendar.event_timing(100, 200, 150).deep_unpack();
check(state === Calendar.EventState.PRESENT && start === -50 && end === 50, 'Event timing');
const events = Calendar.EventStore.new();
const event = new GLib.Variant('(sssbxxx)', ['proof', '#112233', 'Test', false, 100, 200, 1]);
check(events.add_or_update(event, 1) && events.remove('proof'), 'Store and remove event');
const clock = Calendar.SystemClock.new();
for (const id of ['standard-24', 'standard-12']) {
    clock.start(id, false, false, 0.0);
    check(clock.is_running() && clock.get_time().length > 0, id + ' clock text');
    clock.stop();
    check(!clock.is_running() && clock.get_time() === '', 'Stop ' + id);
}
