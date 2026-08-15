/// Net_set_status(argument0)
// argument0: status string
// Small helper so every connection-state change is both stored (for an
// eventual on-screen indicator) and printed to the debug console, per the
// Phase 1 milestone ("two instances can connect... visible via debug output").

status_text = argument0;
show_debug_message("[Net] " + argument0);
