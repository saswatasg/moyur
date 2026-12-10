package main

import (
	"context"
	"crypto/subtle"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"strconv"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
)

// Dialer is where the proxy's connections go: the tunnel's network stack.
type Dialer interface {
	DialContext(ctx context.Context, network, address string) (net.Conn, error)
}

// Proxy is a SOCKS5 server (RFC 1928) on 127.0.0.1 that asks for a user
// name and password (RFC 1929) and does CONNECT alone: what WebKit and
// URLSession use. A name is sent on to the tunnel as a name, so it is
// looked up there.
type Proxy struct {
	listener  net.Listener
	dialer    Dialer
	user      []byte
	pass      []byte
	names     atomic.Int64
	addresses atomic.Int64
}

func Listen(dialer Dialer, user, pass string) (*Proxy, error) {
	if user == "" || pass == "" {
		return nil, errors.New("the proxy needs a user name and a password")
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	p := &Proxy{listener: listener, dialer: dialer, user: []byte(user), pass: []byte(pass)}
	go p.serve()
	return p, nil
}

func (p *Proxy) Port() int { return p.listener.Addr().(*net.TCPAddr).Port }

// Counts: CONNECTs to a name, and to an address.
func (p *Proxy) Counts() (int64, int64) { return p.names.Load(), p.addresses.Load() }

func (p *Proxy) Close() { _ = p.listener.Close() }

func (p *Proxy) serve() {
	for {
		c, err := p.listener.Accept()
		if err != nil {
			return
		}
		go p.handle(c)
	}
}

const (
	replyOK          = 0
	replyFailure     = 1
	replyNetwork     = 3
	replyHost        = 4
	replyRefused     = 5
	replyCommand     = 7
	replyAddressType = 8
)

func (p *Proxy) handle(c net.Conn) {
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(30 * time.Second))
	head := make([]byte, 2)
	if _, err := io.ReadFull(c, head); err != nil || head[0] != 5 {
		return
	}
	methods := make([]byte, head[1])
	if _, err := io.ReadFull(c, methods); err != nil {
		return
	}
	offered := false
	for _, m := range methods {
		if m == 2 {
			offered = true
		}
	}
	if !offered {
		_, _ = c.Write([]byte{5, 0xff})
		return
	}
	_, _ = c.Write([]byte{5, 2})
	// RFC 1929: version 1, user, password.
	if _, err := io.ReadFull(c, head[:2]); err != nil || head[0] != 1 {
		return
	}
	user := make([]byte, head[1])
	if _, err := io.ReadFull(c, user); err != nil {
		return
	}
	if _, err := io.ReadFull(c, head[:1]); err != nil {
		return
	}
	pass := make([]byte, head[0])
	if _, err := io.ReadFull(c, pass); err != nil {
		return
	}
	userOK := subtle.ConstantTimeCompare(user, p.user)
	passOK := subtle.ConstantTimeCompare(pass, p.pass)
	if userOK&passOK != 1 {
		_, _ = c.Write([]byte{1, 1})
		return
	}
	_, _ = c.Write([]byte{1, 0})

	request := make([]byte, 4)
	if _, err := io.ReadFull(c, request); err != nil || request[0] != 5 {
		return
	}
	var host string
	switch request[3] {
	case 1:
		ip := make([]byte, 4)
		if _, err := io.ReadFull(c, ip); err != nil {
			return
		}
		host = net.IP(ip).String()
		p.addresses.Add(1)
	case 4:
		ip := make([]byte, 16)
		if _, err := io.ReadFull(c, ip); err != nil {
			return
		}
		host = net.IP(ip).String()
		p.addresses.Add(1)
	case 3:
		if _, err := io.ReadFull(c, head[:1]); err != nil {
			return
		}
		name := make([]byte, head[0])
		if _, err := io.ReadFull(c, name); err != nil {
			return
		}
		host = string(name)
		p.names.Add(1)
	default:
		reply(c, replyAddressType)
		return
	}
	if _, err := io.ReadFull(c, head[:2]); err != nil {
		return
	}
	port := binary.BigEndian.Uint16(head[:2])
	if request[1] != 1 {
		reply(c, replyCommand)
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	remote, err := p.dialer.DialContext(ctx, "tcp", net.JoinHostPort(host, strconv.Itoa(int(port))))
	cancel()
	if err != nil {
		reply(c, code(err))
		return
	}
	defer remote.Close()
	reply(c, replyOK)
	_ = c.SetDeadline(time.Time{})
	done := make(chan struct{}, 2)
	go func() { _, _ = io.Copy(remote, c); closeWrite(remote); done <- struct{}{} }()
	go func() { _, _ = io.Copy(c, remote); closeWrite(c); done <- struct{}{} }()
	<-done
	<-done
}

func closeWrite(c net.Conn) {
	if w, ok := c.(interface{ CloseWrite() error }); ok {
		_ = w.CloseWrite()
	}
}

func code(err error) byte {
	switch {
	case errors.Is(err, syscall.ECONNREFUSED):
		return replyRefused
	case errors.Is(err, context.DeadlineExceeded):
		return replyHost
	}
	var dns *net.DNSError
	if errors.As(err, &dns) {
		return replyHost
	}
	text := err.Error()
	if strings.Contains(text, "refused") {
		return replyRefused
	}
	for _, s := range []string{"no route", "unreachable", "no such host", "timed out", "timeout"} {
		if strings.Contains(text, s) {
			return replyNetwork
		}
	}
	return replyFailure
}

func reply(c net.Conn, code byte) {
	_, _ = c.Write([]byte{5, code, 0, 1, 0, 0, 0, 0, 0, 0})
}
