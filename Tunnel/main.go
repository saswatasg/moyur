// moyur-tunnel: Moyur's VPN, for Moyur alone (Moyur 0.3.0).
//
// A WireGuard tunnel that lives in this process — wireguard-go on gVisor's
// network stack, no network interface, no administrator password, nothing
// for the rest of the Mac — and a SOCKS5 proxy on 127.0.0.1 that Moyur
// sends everything it fetches through (Proxy.swift, VPN.swift). Names are
// looked up inside the tunnel, at the configuration's DNS servers.
//
// Moyur starts it beside itself (Contents/MacOS) and writes one line of
// JSON to its input: the configuration a person brought (their own, from
// Proton, Mullvad or their own server: Moyur runs no VPN service), and a
// user name and password for the proxy, new each time, so nothing else on
// the Mac can use it. Never on the command line, where `ps` shows it.
//
// It answers on its output, a line of JSON each:
//
//	{"port": 51234}                          ready
//	{"handshake": 1733390000, "rx": …, "tx": …, "names": …, "addresses": …}
//	                                         every two seconds
//	{"error": "…"}                           and then it ends
//
// It ends when its input closes: when Moyur quits, or is killed, it goes
// with it.
//
// Written for Moyur (MIT). wireguard-go is MIT, gVisor Apache 2.0 (see
// THIRD_PARTY_NOTICES.md).
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"sync"
	"time"
)

var out = struct {
	sync.Mutex
	enc *json.Encoder
}{enc: json.NewEncoder(os.Stdout)}

func say(v any) {
	out.Lock()
	defer out.Unlock()
	_ = out.enc.Encode(v)
}

func fail(err error) {
	say(map[string]string{"error": err.Error()})
	os.Exit(2)
}

func main() {
	if len(os.Args) > 1 && os.Args[1] == "--version" {
		fmt.Println("moyur-tunnel 1")
		return
	}
	in := bufio.NewReader(os.Stdin)
	line, err := in.ReadBytes('\n')
	if err != nil && len(line) == 0 {
		fail(fmt.Errorf("no configuration"))
	}
	var config Config
	if err := json.Unmarshal(line, &config); err != nil {
		fail(fmt.Errorf("the configuration isn't readable: %v", err))
	}
	tunnel, err := Open(config)
	if err != nil {
		fail(err)
	}
	proxy, err := Listen(tunnel.Net, config.User, config.Pass)
	if err != nil {
		fail(err)
	}
	say(map[string]int{"port": proxy.Port()})
	go func() {
		for range time.Tick(2 * time.Second) {
			status := tunnel.Status()
			status["names"], status["addresses"] = proxy.Counts()
			say(status)
		}
	}()
	// Moyur closing its end — quitting, or killed — ends this too.
	_, _ = io.Copy(io.Discard, in)
	proxy.Close()
	tunnel.Close()
}
