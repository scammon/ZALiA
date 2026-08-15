/// Net_Game_End()
// Called from the Net object's Game End event. Closes any open sockets so
// the process doesn't leak them, mirroring Input_Game_End.gml's cleanup role
// for the Input singleton.

if (server_socket != noone)
{
    network_destroy(server_socket);
    server_socket = noone;
}

if (socket != noone)
{
    network_destroy(socket);
    socket = noone;
}

var _i = 0;
var _n = ds_list_size(client_sockets);
repeat (_n)
{
    network_destroy(client_sockets[| _i]);
    _i++;
}
ds_list_clear(client_sockets);
