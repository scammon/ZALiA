/// Net_join(argument0)
// argument0: host IP address (string), e.g. "192.168.1.23"
// Connects to a hosted co-op session. Debug-triggered for now (Net_step.gml).
// GM:S 1.4's network_connect() blocks by default (no network_set_config call
// anywhere in this project puts it in non-blocking mode), so success/failure
// is known synchronously here and we send the HELLO immediately - Net_async.gml
// only has to handle the host's ACK reply, not a deferred connect event.
// Called from Net's own Step event, so self is already the Net instance.

var _ip = argument0;

if (role != role_NONE)
{
    Net_set_status("Already hosting/connected - restart the game to change roles.");
    exit;
}

socket = network_create_socket(network_socket_tcp);

if (socket < 0)
{
    Net_set_status("Failed to create a socket to connect with.");
    exit;
}

var _result = network_connect(socket, _ip, port);

if (_result < 0)
{
    Net_set_status("Failed to connect to " + _ip + ":" + string(port) + ".");
    network_destroy(socket);
    socket = noone;
    exit;
}

role = role_CLIENT;
Net_set_status("Connected - saying hello...");
Net_send_msg(socket, msg_HELLO, "");
