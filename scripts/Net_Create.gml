/// Net_Create()
// Initializes the networking singleton. Called once from obj_start_Create.gml
// alongside the other persistent singleton managers (Input, f, g, p).
//
// Phase 1 (foundation): host/join a direct TCP connection and exchange a
// hello/ack handshake. No gameplay state is sent yet - see Net_async.gml.

// -- role --
role_NONE   = 0;
role_HOST   = 1;
role_CLIENT = 2;
role        = role_NONE;

// -- connection state --
port             = 6510;
server_socket    = noone;              // listener socket (host only)
socket           = noone;              // this client's connection socket (client only)
client_sockets   = ds_list_create();   // connected client sockets, one per joined player (host only)
is_connected     = false;              // client only: true once the host has ack'd us

// -- message type tags (first byte of every packet) --
msg_HELLO = 0;  // client -> host, sent right after connecting
msg_ACK   = 1;  // host -> client, sent in reply to HELLO

status_text = "";  // last connection status, drawn for debugging (see Net_step.gml)
