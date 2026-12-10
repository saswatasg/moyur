// A WireGuard server for Moyur's probes (Tests/moyur_vpn.py), never in the
// app: prints the client's .conf as one line of JSON, then the counts each
// time a line comes in on its input, and ends when its input closes.
package main

import (
	"bufio"
	"encoding/json"
	"os"

	"moyur/tunnel/testpeer"
)

func main() {
	peer, err := testpeer.Start()
	if err != nil {
		_ = json.NewEncoder(os.Stdout).Encode(map[string]string{"error": err.Error()})
		os.Exit(2)
	}
	out := json.NewEncoder(os.Stdout)
	_ = out.Encode(map[string]string{"conf": peer.Conf()})
	in := bufio.NewScanner(os.Stdin)
	for in.Scan() {
		_ = out.Encode(map[string]int64{"hits": peer.Hits.Load(), "lookups": peer.Lookups.Load()})
	}
	peer.Close()
}
