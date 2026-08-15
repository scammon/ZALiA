/// Net_step()
// Called from the Net object's Step event. Phase 1 only: debug-key triggers
// for hosting/joining, since there's no menu UI for this yet (that's a later
// polish pass once the transport itself is proven out). F5 hosts, F6 prompts
// for an IP and joins it.

if (keyboard_check_pressed(vk_f5))
{
    Net_host_start();
}

if (keyboard_check_pressed(vk_f6))
{
    var _ip = get_string("Host IP address to join:", "127.0.0.1");
    if (_ip != "") Net_join(_ip);
}
