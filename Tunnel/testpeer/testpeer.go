// Package testpeer is a WireGuard server for tests, on this Mac alone: a
// peer on 127.0.0.1 whose own network (10.66.0.1, in this process) answers
// every name with itself and serves a page that says who reached it. A
// request that arrives there came through the tunnel; one that didn't,
// didn't. Never in the app: Tunnel's tests and Tests/moyur_vpn.py use it.
package testpeer

import (
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"sync/atomic"

	"golang.org/x/crypto/curve25519"
	"golang.org/x/net/dns/dnsmessage"
	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

var (
	Server = netip.MustParseAddr("10.66.0.1")
	Client = netip.MustParseAddr("10.66.0.2")
)

type Peer struct {
	ClientPrivate string // base64
	ServerPublic  string
	Endpoint      string // 127.0.0.1:port
	Hits          atomic.Int64
	Lookups       atomic.Int64
	device        *device.Device
}

func keys() (private, public []byte) {
	private = make([]byte, 32)
	_, _ = rand.Read(private)
	private[0] &= 248
	private[31] = (private[31] & 127) | 64
	public, _ = curve25519.X25519(private, curve25519.Basepoint)
	return
}

func Start() (*Peer, error) {
	serverPrivate, serverPublic := keys()
	clientPrivate, clientPublic := keys()
	tunDevice, tnet, err := netstack.CreateNetTUN([]netip.Addr{Server}, nil, 1420)
	if err != nil {
		return nil, err
	}
	dev := device.NewDevice(tunDevice, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	uapi := fmt.Sprintf("private_key=%s\nlisten_port=0\npublic_key=%s\nallowed_ip=%s/32\n",
		hex.EncodeToString(serverPrivate), hex.EncodeToString(clientPublic), Client)
	if err := dev.IpcSet(uapi); err != nil {
		return nil, err
	}
	if err := dev.Up(); err != nil {
		return nil, err
	}
	state, _ := dev.IpcGet()
	port := ""
	for _, line := range strings.Split(state, "\n") {
		if v, ok := strings.CutPrefix(line, "listen_port="); ok {
			port = v
		}
	}
	p := &Peer{
		ClientPrivate: base64.StdEncoding.EncodeToString(clientPrivate),
		ServerPublic:  base64.StdEncoding.EncodeToString(serverPublic),
		Endpoint:      "127.0.0.1:" + port,
		device:        dev,
	}
	listener, err := tnet.ListenTCPAddrPort(netip.AddrPortFrom(Server, 80))
	if err != nil {
		return nil, err
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/ip", func(w http.ResponseWriter, r *http.Request) {
		p.Hits.Add(1)
		host, _, _ := net.SplitHostPort(r.RemoteAddr)
		w.Header().Set("Content-Type", "text/plain")
		fmt.Fprint(w, host)
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		p.Hits.Add(1)
		host, _, _ := net.SplitHostPort(r.RemoteAddr)
		w.Header().Set("Content-Type", "text/html")
		fmt.Fprintf(w, "<!doctype html><title>Through the tunnel</title><p id=via>%s</p><p id=host>%s</p>", host, r.Host)
	})
	go func() { _ = http.Serve(listener, mux) }()
	udp, err := tnet.ListenUDPAddrPort(netip.AddrPortFrom(Server, 53))
	if err != nil {
		return nil, err
	}
	go p.answer(udp)
	return p, nil
}

// Every A question gets 10.66.0.1; any other, no answer.
func (p *Peer) answer(udp net.PacketConn) {
	buf := make([]byte, 1500)
	for {
		n, from, err := udp.ReadFrom(buf)
		if err != nil {
			return
		}
		var parser dnsmessage.Parser
		header, err := parser.Start(buf[:n])
		if err != nil {
			continue
		}
		question, err := parser.Question()
		if err != nil {
			continue
		}
		p.Lookups.Add(1)
		builder := dnsmessage.NewBuilder(nil, dnsmessage.Header{ID: header.ID, Response: true, Authoritative: true})
		builder.EnableCompression()
		_ = builder.StartQuestions()
		_ = builder.Question(question)
		_ = builder.StartAnswers()
		if question.Type == dnsmessage.TypeA {
			_ = builder.AResource(dnsmessage.ResourceHeader{Name: question.Name, Class: dnsmessage.ClassINET, TTL: 60},
				dnsmessage.AResource{A: Server.As4()})
		}
		reply, err := builder.Finish()
		if err == nil {
			_, _ = udp.WriteTo(reply, from)
		}
	}
}

// Conf is the client's side, as a WireGuard app would export it.
func (p *Peer) Conf() string {
	return fmt.Sprintf("[Interface]\nPrivateKey = %s\nAddress = %s/32\nDNS = %s\n\n[Peer]\nPublicKey = %s\nEndpoint = %s\nAllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25\n",
		p.ClientPrivate, Client, Server, p.ServerPublic, p.Endpoint)
}

func (p *Peer) Close() { p.device.Close() }
