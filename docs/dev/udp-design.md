# UDP in `<net>` (design note)

Status: the blocking and non-blocking calls are implemented (unreleased, in the changelog's
`[Unreleased]` section); the async calls are not written yet.

**Audience:** stdlib maintainers. Assumes `<net>`, `<net_async>` and `<dns>`.

## Why

`<net>` was TCP only. A game's netcode (state snapshots at 20 to 60 Hz, where a late packet is
worth less than a lost one), LAN discovery by broadcast, and protocols such as DNS, QUIC
experiments or OSC all need datagrams. A program declared `sendto` and `recvfrom` itself
and filled a `sockaddr_in` by hand, with a layout that differs between macOS, Linux and
Windows (`sin_len` on macOS, `sockaddr_in6` sizes, Winsock error codes).

What existed and stayed: `net_tcp_connect` already reached IPv6 hosts through getaddrinfo,
`net_set_nonblocking` and `net_would_block` existed (the first in `<net_async>`; it moved to
`<net>` with this change), and
`net_wait_ready` polled one socket with a deadline.

## What was missing

1. Datagram sockets: open, bind, send to an address, receive with the sender's address.
2. An address value that holds IPv4 or IPv6 and survives a round trip (receive from a peer,
   answer the same peer, compare two peers, print one), without the program seeing
   `sockaddr` layouts.
3. Non-blocking sockets without importing the async stack: a game loop polls its socket once
   a frame and has no event loop.

## Design

### The address

```eskiu
struct NetAddr {
    int family;          // NET_IPV4 or NET_IPV6 (0: unset)
    uint16 port;         // host order
    uint8[16] ip;        // IPv4 in the first 4 bytes, network order
    uint32 scope;        // IPv6 scope id (link-local), else 0
}
```

A plain value (28 bytes on every target), copied freely, compared with `NetAddr_equal`.
The module converts to and from the platform's `sockaddr_in` / `sockaddr_in6` at each call,
so the per-OS layouts stay in one private file.

- `bool net_addr_parse(string text, uint16 port, *NetAddr out)`: a literal IPv4 or IPv6
  address ("192.168.1.4", "::1", "fe80::1%en0"), no lookup.
- `bool net_addr_resolve(string host, uint16 port, *NetAddr out)`: `<dns>`'s getaddrinfo,
  first address, preferring the family the caller already has open when given one.
- `string NetAddr_format(*NetAddr self)`: "192.168.1.4:9000" or "[::1]:9000" (the caller
  frees it).
- `bool NetAddr_equal(*NetAddr a, *NetAddr b)`.

### Datagram sockets

```eskiu
int fd = net_udp_bind("", 9000);          // every interface, IPv4 and IPv6 when the OS allows
net_set_nonblocking(fd);
NetAddr from;
int64 n = net_recvfrom(fd, buf, 1500, &from);
if (n >= 0) net_sendto(fd, reply, len, &from);
```

- `int net_udp_bind(string host, uint16 port)`: a datagram socket bound to `host` ("" for
  every interface: an IPv6 socket with `IPV6_V6ONLY` off, so IPv4 peers arrive as mapped
  addresses that `net_recvfrom` turns back into `NET_IPV4`; an IPv4 socket where IPv6 is
  missing). Port 0 picks a free port; `net_local_addr(fd, &addr)` reads it back. Returns the
  fd or -1.
- `int net_udp_open(int family)`: an unbound datagram socket for a client (the OS binds it
  on the first send).
- `int64 net_sendto(int fd, *void buf, int64 n, *NetAddr to)`: the bytes sent or -1.
- `int64 net_recvfrom(int fd, *void buf, int64 cap, *NetAddr from)`: one datagram, the bytes
  read or -1 (`net_would_block()` on a non-blocking socket with nothing waiting). A datagram
  longer than `cap` is cut to `cap` on every OS (Windows reports `WSAEMSGSIZE`, which the
  module turns into the cut length, as POSIX does).
- `int net_udp_connect(int fd, *NetAddr to)`: fixes the peer, after which `net_send` and
  `net_recv` work and datagrams from other addresses are dropped by the OS.
- `int net_set_broadcast(int fd, bool on)` (`SO_BROADCAST`), for LAN discovery on IPv4.
  Multicast (`IP_ADD_MEMBERSHIP`, `IPV6_JOIN_GROUP`) is left for later.
- `net_close` closes it, as for TCP.

`net_set_nonblocking` moves from `<net_async>` into `<net>`; `<net_async>` imports `<net>`
already, so its callers do not change.

### Windows

- `WSAStartup` through `_net_wsa_init`, as today.
- A datagram to a closed port makes the next `recvfrom` fail with `WSAECONNRESET` (an ICMP
  port-unreachable report). A game server would see a disconnected client as a broken
  socket. `net_udp_bind` and `net_udp_open` turn it off with `SIO_UDP_CONNRESET`.
- Errors normalize as `net_would_block` already does (`WSAEWOULDBLOCK` is "would block").

### Async

`net_recvfrom_async(EventLoop*, fd, buf, cap, *NetAddr)` and `net_sendto_async` in
`<net_async>`, on the same readiness wait as `net_read_async`. Not written yet: it is the
next step now that the blocking and non-blocking calls exist.

### Out of scope

Multicast, `SO_REUSEPORT`, `recvmmsg` / `sendmmsg` batching, ECN and GSO, and an IPv6
`net_tcp_listen` (worth doing with the same `NetAddr`, as a follow-up). WebAssembly has no
sockets of its own: the calls compile there as TCP's do, over emscripten's emulation.

## Layout and tests

- `stdlib/_net/addr.esk` (the `NetAddr` conversions and the per-OS `sockaddr` layouts) and
  `stdlib/_net/udp.esk`, imported by `net.esk`, which stays under 600 lines.
- `tests/net_udp.esk`: loopback echo over IPv4 and IPv6, a cut datagram, a non-blocking
  receive with nothing waiting, `NetAddr_format` round trips. Runs in CI on macOS, Linux and
  Windows (the Windows job checks the `SIO_UDP_CONNRESET` path with a send to a closed port).
- Stdlib only: no language change, so nothing in the compilers. The self-host does not use
  `<net>`.
- `docs/lang/spec.md` (its `<net>` entry) lists the UDP calls; the CHANGELOG has them under
  Added.
