// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 buntatoes
//
// Native Windows PE64 netsh.exe (Network Shell CLI).
// Supports interface ip/ipv4 show config|addresses|interfaces|dns, int ip reset,
// wlan show interfaces|profiles, advfirewall show/set, winsock reset,
// http show servicestate, dump, and /?.

const std = @import("std");
const rt = @import("win_rt.zig");

pub const panic = std.debug.no_panic;

const NETSH_REG_KEY = "Software\\Vodka\\Netsh";
const FW_REG_KEY = "Software\\Vodka\\Firewall";

fn printUsage() void {
    rt.println("Usage: netsh [-a AliasFile] [-c Context] [-r RemoteMachine] [-u [DomainName\\]UserName] [Command | -f ScriptFile]");
    rt.println("");
    rt.println("The following commands are available:");
    rt.println("  interface ip show config      - Displays IP address and additional configuration.");
    rt.println("  interface ip show addresses   - Displays IP address configurations.");
    rt.println("  interface ip show interfaces  - Displays interface parameters.");
    rt.println("  interface ip reset            - Resets TCP/IP and related components.");
    rt.println("  wlan show interfaces          - Displays a list of wireless LAN interfaces.");
    rt.println("  advfirewall show allprofiles  - Displays properties for all firewall profiles.");
    rt.println("  advfirewall set allprofiles   - Sets properties for all firewall profiles.");
    rt.println("  winsock reset                 - Resets the Winsock Catalog to a clean state.");
    rt.println("  http show servicestate        - Displays a snapshot of the HTTP service.");
    rt.println("  dump                          - Displays a configuration script.");
    rt.println("  /?                            - Displays help.");
}

fn showIpConfig(detailed: bool) void {
    rt.println("");
    rt.println("Configuration for interface \"Ethernet\"");
    rt.println("    DHCP enabled:                         Yes");
    rt.println("    IP Address:                           10.0.2.15");
    rt.println("    Subnet Prefix:                        10.0.2.0/24 (mask 255.255.255.0)");
    rt.println("    Default Gateway:                      10.0.2.2");
    rt.println("    Gateway Metric:                       0");
    rt.println("    InterfaceMetric:                      25");
    if (detailed) {
        rt.println("    DNS servers configured through DHCP:  10.0.2.3");
        rt.println("    Register with which suffix:           Primary only");
        rt.println("    WINS servers configured through DHCP: None");
    }
    rt.println("");
    rt.println("Configuration for interface \"Loopback Pseudo-Interface 1\"");
    rt.println("    DHCP enabled:                         No");
    rt.println("    IP Address:                           127.0.0.1");
    rt.println("    Subnet Prefix:                        127.0.0.0/8 (mask 255.0.0.0)");
    rt.println("    InterfaceMetric:                      75");
    if (detailed) {
        rt.println("    Statically Configured DNS Servers:    None");
        rt.println("    Register with which suffix:           None");
        rt.println("    Statically Configured WINS Servers:   None");
    }
    rt.println("");
}

fn showInterfaces() void {
    rt.println("");
    rt.println("Idx     Met         MTU          State                Name");
    rt.println("---  ----------  ----------  ------------  ---------------------------");
    rt.println("  1          75  4294967295  connected     Loopback Pseudo-Interface 1");
    rt.println("  2          25        1500  connected     Ethernet");
    rt.println("");
}

fn showWlanInterfaces() void {
    rt.println("");
    rt.println("There is 1 interface on the system:");
    rt.println("");
    rt.println("    Name                   : Wi-Fi");
    rt.println("    Description            : Virtual Wireless Network Adapter");
    rt.println("    GUID                   : 4b3c9e10-8a72-4d61-9c0e-1234567890ab");
    rt.println("    Physical address       : 02:00:00:00:00:01");
    rt.println("    State                  : disconnected");
    rt.println("    Radio status           : Hardware On");
    rt.println("                             Software On");
    rt.println("    Hosted network status  : Not available");
    rt.println("");
}

fn getFirewallState(profile: []const u8, buf: []u8) []const u8 {
    if (rt.regQueryString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, profile, buf)) |val| {
        if (val.len > 0) return val;
    }
    return "ON";
}

fn printFirewallProfile(title: []const u8, key_name: []const u8) void {
    var buf: [32]u8 = @splat(0);
    const state = getFirewallState(key_name, &buf);
    rt.print(title);
    rt.println(" Settings:");
    rt.println("----------------------------------------------------------------------");
    rt.print("State                                 ");
    rt.println(state);
    rt.println("Firewall Policy                       BlockInbound,AllowOutbound");
    rt.println("LocalFirewallRules                    N/A (GPO-store only)");
    rt.println("LocalConSecRules                      N/A (GPO-store only)");
    rt.println("InboundUserNotification               Disable");
    rt.println("RemoteManagement                      Disable");
    rt.println("UnicastResponseToMulticast            Enable");
    rt.println("");
    rt.println("Logging:");
    rt.println("LogAllowedConnections                 Disable");
    rt.println("LogDroppedConnections                 Disable");
    rt.println("FileName                              C:\\Windows\\System32\\LogFiles\\Firewall\\pfirewall.log");
    rt.println("MaxFileSize                           4096");
    rt.println("");
}

fn showAdvFirewall(sub: []const u8) void {
    if (rt.eqlIgnoreCase(sub, "domainprofile")) {
        printFirewallProfile("Domain Profile", "DomainProfile");
    } else if (rt.eqlIgnoreCase(sub, "privateprofile")) {
        printFirewallProfile("Private Profile", "PrivateProfile");
    } else if (rt.eqlIgnoreCase(sub, "publicprofile")) {
        printFirewallProfile("Public Profile", "PublicProfile");
    } else {
        printFirewallProfile("Domain Profile", "DomainProfile");
        printFirewallProfile("Private Profile", "PrivateProfile");
        printFirewallProfile("Public Profile", "PublicProfile");
    }
    rt.println("Ok.");
}

fn showHttpServiceState() void {
    rt.println("");
    rt.println("Snapshot of HTTP service state (Server Session View):");
    rt.println("-----------------------------------------------------");
    rt.println("Server session ID: FF00000120000001");
    rt.println("    Version: 2.0");
    rt.println("    State: Active");
    rt.println("    Properties:");
    rt.println("        Max bandwidth: 4294967295");
    rt.println("        Timeouts:");
    rt.println("            Entity body timeout (secs): 120");
    rt.println("            Drain entity body timeout (secs): 120");
    rt.println("            Request queue timeout (secs): 120");
    rt.println("            Idle connection timeout (secs): 120");
    rt.println("            Header wait timeout (secs): 120");
    rt.println("            Minimum send rate (bytes/sec): 150");
    rt.println("    URL groups: 0");
    rt.println("");
}

fn dumpConfig() void {
    rt.println("# ----------------------------------");
    rt.println("# Interface IPv4 Configuration");
    rt.println("# ----------------------------------");
    rt.println("pushd interface ipv4");
    rt.println("reset");
    rt.println("set global icmpredirects=enabled");
    rt.println("popd");
    rt.println("");
    rt.println("# ----------------------------------");
    rt.println("# AdvFirewall Configuration");
    rt.println("# ----------------------------------");
    rt.println("pushd advfirewall");
    rt.println("set allprofiles state on");
    rt.println("popd");
    rt.println("# End of configuration.");
}

pub export fn wWinMainCRTStartup() callconv(.winapi) noreturn {
    var args = rt.ArgIter.initFromCmdLine();
    var toks: [16][]const u8 = undefined;
    var ntok: usize = 0;

    while (args.next()) |arg| {
        if (ntok < toks.len) {
            toks[ntok] = arg;
            ntok += 1;
        }
    }

    if (ntok == 0 or rt.eqlIgnoreCase(toks[0], "/?") or rt.eqlIgnoreCase(toks[0], "-?") or
        rt.eqlIgnoreCase(toks[0], "--help") or rt.eqlIgnoreCase(toks[0], "help"))
    {
        printUsage();
        rt.ExitProcess(0);
    }

    const c0 = toks[0];

    if (rt.eqlIgnoreCase(c0, "dump")) {
        dumpConfig();
        rt.ExitProcess(0);
    }

    if (rt.eqlIgnoreCase(c0, "interface") or rt.eqlIgnoreCase(c0, "int")) {
        if (ntok < 2) {
            printUsage();
            rt.ExitProcess(1);
        }
        const c1 = toks[1];
        if (rt.eqlIgnoreCase(c1, "show") and ntok >= 3 and (rt.eqlIgnoreCase(toks[2], "interface") or rt.eqlIgnoreCase(toks[2], "interfaces"))) {
            showInterfaces();
            rt.ExitProcess(0);
        }
        if (rt.eqlIgnoreCase(c1, "ip") or rt.eqlIgnoreCase(c1, "ipv4")) {
            if (ntok >= 3 and rt.eqlIgnoreCase(toks[2], "reset")) {
                _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NETSH_REG_KEY, "IpReset", "1");
                rt.println("Resetting Global, OK!");
                rt.println("Resetting Interface, OK!");
                rt.println("Resetting Unicast Address, OK!");
                rt.println("Resetting Route, OK!");
                rt.println("Restart the computer to complete this action.");
                rt.ExitProcess(0);
            }
            if (ntok >= 4 and (rt.eqlIgnoreCase(toks[2], "show") or rt.eqlIgnoreCase(toks[2], "sh"))) {
                const what = toks[3];
                if (rt.eqlIgnoreCase(what, "config")) {
                    showIpConfig(true);
                    rt.ExitProcess(0);
                }
                if (rt.eqlIgnoreCase(what, "addresses") or rt.eqlIgnoreCase(what, "address")) {
                    showIpConfig(false);
                    rt.ExitProcess(0);
                }
                if (rt.eqlIgnoreCase(what, "interfaces") or rt.eqlIgnoreCase(what, "interface")) {
                    showInterfaces();
                    rt.ExitProcess(0);
                }
                if (rt.eqlIgnoreCase(what, "dns") or rt.eqlIgnoreCase(what, "dnsservers")) {
                    rt.println("");
                    rt.println("Configuration for interface \"Ethernet\"");
                    rt.println("    DNS servers configured through DHCP:  10.0.2.3");
                    rt.println("    Register with which suffix:           Primary only");
                    rt.println("");
                    rt.ExitProcess(0);
                }
            }
        }
        rt.eprintln("The following command was not found in the interface context.");
        rt.ExitProcess(1);
    }

    if (rt.eqlIgnoreCase(c0, "wlan")) {
        if (ntok >= 3 and (rt.eqlIgnoreCase(toks[1], "show") or rt.eqlIgnoreCase(toks[1], "sh"))) {
            if (rt.eqlIgnoreCase(toks[2], "interfaces")) {
                showWlanInterfaces();
                rt.ExitProcess(0);
            }
            if (rt.eqlIgnoreCase(toks[2], "profiles")) {
                rt.println("Profiles on interface Wi-Fi:");
                rt.println("    <None>");
                rt.ExitProcess(0);
            }
            if (rt.eqlIgnoreCase(toks[2], "drivers")) {
                rt.println("Interface name: Wi-Fi");
                rt.println("    Driver                    : Virtual Wireless LAN Driver");
                rt.println("    Vendor                    : Vodka");
                rt.println("    Radio types supported     : 802.11n 802.11g 802.11b 802.11ac");
                rt.ExitProcess(0);
            }
        }
        rt.eprintln("The following command was not found in the wlan context.");
        rt.ExitProcess(1);
    }

    if (rt.eqlIgnoreCase(c0, "advfirewall") or rt.eqlIgnoreCase(c0, "adv")) {
        if (ntok >= 3 and rt.eqlIgnoreCase(toks[1], "show")) {
            showAdvFirewall(toks[2]);
            rt.ExitProcess(0);
        }
        if (ntok >= 5 and rt.eqlIgnoreCase(toks[1], "set")) {
            const prof = toks[2];
            if (rt.eqlIgnoreCase(toks[3], "state")) {
                const st = if (rt.eqlIgnoreCase(toks[4], "off")) "OFF" else "ON";
                if (rt.eqlIgnoreCase(prof, "allprofiles")) {
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, "DomainProfile", st);
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, "PrivateProfile", st);
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, "PublicProfile", st);
                } else if (rt.eqlIgnoreCase(prof, "domainprofile")) {
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, "DomainProfile", st);
                } else if (rt.eqlIgnoreCase(prof, "privateprofile")) {
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, "PrivateProfile", st);
                } else if (rt.eqlIgnoreCase(prof, "publicprofile")) {
                    _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, FW_REG_KEY, "PublicProfile", st);
                }
                rt.println("Ok.");
                rt.ExitProcess(0);
            }
        }
        rt.eprintln("The following command was not found in the advfirewall context.");
        rt.ExitProcess(1);
    }

    if (rt.eqlIgnoreCase(c0, "winsock")) {
        if (ntok >= 2 and rt.eqlIgnoreCase(toks[1], "reset")) {
            _ = rt.regSetString(rt.HKEY_LOCAL_MACHINE, NETSH_REG_KEY, "WinsockReset", "1");
            rt.println("");
            rt.println("Sucessfully reset the Winsock Catalog.");
            rt.println("You must restart the computer in order to complete the reset.");
            rt.println("");
            rt.ExitProcess(0);
        }
        if (ntok >= 3 and rt.eqlIgnoreCase(toks[1], "show") and rt.eqlIgnoreCase(toks[2], "catalog")) {
            rt.println("Winsock Catalog Provider Entry");
            rt.println("------------------------------------------------------");
            rt.println("Description:        MSAFD Tcpip [TCP/IP]");
            rt.println("Protocol:           TCP/IP");
            rt.println("Address Family:     2");
            rt.println("Socket Type:        1");
            rt.ExitProcess(0);
        }
        rt.eprintln("The following command was not found in the winsock context.");
        rt.ExitProcess(1);
    }

    if (rt.eqlIgnoreCase(c0, "http")) {
        if (ntok >= 3 and rt.eqlIgnoreCase(toks[1], "show")) {
            if (rt.eqlIgnoreCase(toks[2], "servicestate")) {
                showHttpServiceState();
                rt.ExitProcess(0);
            }
            if (rt.eqlIgnoreCase(toks[2], "urlacl")) {
                rt.println("URL Reservations:");
                rt.println("-----------------");
                rt.println("    Reserved URL            : http://+:5985/wsman/");
                rt.println("        User: NT SERVICE\\WinRM");
                rt.println("            Listen: Yes");
                rt.ExitProcess(0);
            }
        }
        rt.eprintln("The following command was not found in the http context.");
        rt.ExitProcess(1);
    }

    rt.eprint("The following command was not found: ");
    rt.eprintln(c0);
    rt.ExitProcess(1);
}
