package main

import (
	"context"
	"io"
	"net"
	"net/http"
	"testing"
	"time"

	"golang.org/x/net/proxy"
	"moyur/tunnel/testpeer"
)

// Offline, on this Mac alone: a tunnel to the test peer, the proxy in front
// of it, and a page fetched the way Moyur fetches one.
func TestAPageComesThroughTheTunnel(t *testing.T) {
	peer, err := testpeer.Start()
	if err != nil {
		t.Fatal(err)
	}
	defer peer.Close()
	tunnel, err := Open(Config{
		PrivateKey: peer.ClientPrivate,
		Addresses:  []string{testpeer.Client.String() + "/32"},
		DNS:        []string{testpeer.Server.String()},
		Peers: []Peer{{
			PublicKey: peer.ServerPublic, Endpoint: peer.Endpoint,
			AllowedIPs: []string{"0.0.0.0/0", "::/0"}, Keepalive: 25,
		}},
	})
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Close()
	socks, err := Listen(tunnel.Net, "moyur", "secret")
	if err != nil {
		t.Fatal(err)
	}
	defer socks.Close()
	address := socks.listener.Addr().String()

	get := func(user, pass, url string) (string, error) {
		dialer, err := proxy.SOCKS5("tcp", address, &proxy.Auth{User: user, Password: pass}, proxy.Direct)
		if err != nil {
			return "", err
		}
		client := &http.Client{Timeout: 15 * time.Second, Transport: &http.Transport{
			DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
				return dialer.(proxy.ContextDialer).DialContext(ctx, network, addr)
			},
		}}
		answer, err := client.Get(url)
		if err != nil {
			return "", err
		}
		defer answer.Body.Close()
		body, err := io.ReadAll(answer.Body)
		return string(body), err
	}

	// A name: looked up inside the tunnel (the peer answers every name
	// with itself), then reached through it.
	body, err := get("moyur", "secret", "http://news.example.test/ip")
	if err != nil {
		t.Fatal(err)
	}
	if body != testpeer.Client.String() {
		t.Fatalf("reached from %q, not the tunnel's own address", body)
	}
	if peer.Lookups.Load() == 0 {
		t.Fatal("the name wasn't looked up inside the tunnel")
	}
	names, _ := socks.Counts()
	if names != 1 {
		t.Fatalf("names = %d", names)
	}
	if status := tunnel.Status(); status["handshake"] == 0 || status["rx"] == 0 {
		t.Fatalf("no handshake: %v", status)
	}
	// An address works too.
	if body, err := get("moyur", "secret", "http://10.66.0.1/ip"); err != nil || body != testpeer.Client.String() {
		t.Fatalf("by address: %q %v", body, err)
	}
	// Somebody else on the Mac, without the password, gets nothing.
	if _, err := get("moyur", "wrong", "http://news.example.test/ip"); err == nil {
		t.Fatal("a wrong password was let through")
	}
	// An address the tunnel can't reach fails; it never goes direct.
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	dialer, _ := proxy.SOCKS5("tcp", address, &proxy.Auth{User: "moyur", Password: "secret"}, proxy.Direct)
	if c, err := dialer.(proxy.ContextDialer).DialContext(ctx, "tcp", "10.66.0.9:80"); err == nil {
		c.Close()
		t.Fatal("reached an address with nothing there")
	}
}

func TestABadConfigurationSaysWhy(t *testing.T) {
	for _, c := range []Config{
		{PrivateKey: "nope", Addresses: []string{"10.0.0.2/32"}, Peers: []Peer{{PublicKey: "x"}}},
		{PrivateKey: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", Addresses: []string{"10.0.0.2/32"}},
		{PrivateKey: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=", Addresses: []string{"ten"}, Peers: []Peer{{PublicKey: "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="}}},
	} {
		if _, err := Open(c); err == nil {
			t.Fatalf("opened %+v", c)
		}
	}
	if _, err := Listen(nil, "", ""); err == nil {
		t.Fatal("a proxy with no password")
	}
}
