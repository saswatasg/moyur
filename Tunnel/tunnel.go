package main

import (
	"bufio"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"net"
	"net/netip"
	"strconv"
	"strings"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

// Config is a WireGuard configuration as Moyur reads it from a .conf file
// (VPN.swift), plus the proxy's user name and password.
type Config struct {
	PrivateKey string   `json:"privateKey"`
	Addresses  []string `json:"addresses"`
	DNS        []string `json:"dns"`
	MTU        int      `json:"mtu"`
	Peers      []Peer   `json:"peers"`
	User       string   `json:"user"`
	Pass       string   `json:"pass"`
}

type Peer struct {
	PublicKey    string   `json:"publicKey"`
	PresharedKey string   `json:"presharedKey"`
	Endpoint     string   `json:"endpoint"`
	AllowedIPs   []string `json:"allowedIPs"`
	Keepalive    int      `json:"keepalive"`
}

type Tunnel struct {
	Net    *netstack.Net
	device *device.Device
}

func key(text, what string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(strings.TrimSpace(text))
	if err != nil || len(raw) != 32 {
		return "", fmt.Errorf("the %s isn't a WireGuard key", what)
	}
	return hex.EncodeToString(raw), nil
}

// Open brings the tunnel up inside this process.
func Open(c Config) (*Tunnel, error) {
	private, err := key(c.PrivateKey, "private key")
	if err != nil {
		return nil, err
	}
	if len(c.Peers) == 0 {
		return nil, fmt.Errorf("the configuration has no [Peer]")
	}
	var local []netip.Addr
	for _, a := range c.Addresses {
		a = strings.TrimSpace(a)
		if p, err := netip.ParsePrefix(a); err == nil {
			local = append(local, p.Addr())
		} else if addr, err := netip.ParseAddr(a); err == nil {
			local = append(local, addr)
		} else {
			return nil, fmt.Errorf("the address %q isn't an IP address", a)
		}
	}
	if len(local) == 0 {
		return nil, fmt.Errorf("the configuration has no Address")
	}
	var dns []netip.Addr
	for _, d := range c.DNS {
		if addr, err := netip.ParseAddr(strings.TrimSpace(d)); err == nil {
			dns = append(dns, addr)
		}
	}
	if len(dns) == 0 {
		// Looked up through the tunnel all the same, never by the Mac.
		dns = []netip.Addr{netip.MustParseAddr("1.1.1.1"), netip.MustParseAddr("9.9.9.9")}
	}
	mtu := c.MTU
	if mtu <= 0 {
		mtu = 1420
	}
	tunDevice, tnet, err := netstack.CreateNetTUN(local, dns, mtu)
	if err != nil {
		return nil, err
	}
	var uapi strings.Builder
	fmt.Fprintf(&uapi, "private_key=%s\n", private)
	for _, p := range c.Peers {
		public, err := key(p.PublicKey, "peer's public key")
		if err != nil {
			return nil, err
		}
		fmt.Fprintf(&uapi, "public_key=%s\n", public)
		if p.PresharedKey != "" {
			shared, err := key(p.PresharedKey, "preshared key")
			if err != nil {
				return nil, err
			}
			fmt.Fprintf(&uapi, "preshared_key=%s\n", shared)
		}
		if p.Endpoint != "" {
			// The server's own name is the one thing looked up outside the
			// tunnel: the tunnel can't start without it.
			endpoint, err := net.ResolveUDPAddr("udp", p.Endpoint)
			if err != nil {
				return nil, fmt.Errorf("the server %s can't be found: %v", p.Endpoint, err)
			}
			fmt.Fprintf(&uapi, "endpoint=%s\n", endpoint.AddrPort().String())
		}
		if p.Keepalive > 0 {
			fmt.Fprintf(&uapi, "persistent_keepalive_interval=%d\n", p.Keepalive)
		}
		for _, allowed := range p.AllowedIPs {
			prefix, err := netip.ParsePrefix(strings.TrimSpace(allowed))
			if err != nil {
				return nil, fmt.Errorf("AllowedIPs %q isn't a range of addresses", allowed)
			}
			fmt.Fprintf(&uapi, "allowed_ip=%s\n", prefix.String())
		}
	}
	dev := device.NewDevice(tunDevice, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	if err := dev.IpcSet(uapi.String()); err != nil {
		dev.Close()
		return nil, fmt.Errorf("WireGuard didn't take the configuration: %v", err)
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return nil, err
	}
	return &Tunnel{Net: tnet, device: dev}, nil
}

// Status: the latest handshake with any peer (Unix seconds, 0 for none
// yet) and the bytes each way.
func (t *Tunnel) Status() map[string]int64 {
	status := map[string]int64{"handshake": 0, "rx": 0, "tx": 0}
	text, err := t.device.IpcGet()
	if err != nil {
		return status
	}
	scanner := bufio.NewScanner(strings.NewReader(text))
	for scanner.Scan() {
		name, value, ok := strings.Cut(scanner.Text(), "=")
		if !ok {
			continue
		}
		n, _ := strconv.ParseInt(value, 10, 64)
		switch name {
		case "last_handshake_time_sec":
			if n > status["handshake"] {
				status["handshake"] = n
			}
		case "rx_bytes":
			status["rx"] += n
		case "tx_bytes":
			status["tx"] += n
		}
	}
	return status
}

func (t *Tunnel) Close() { t.device.Close() }
