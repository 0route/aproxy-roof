// QUIC для стенда: сервер возвращает адрес клиента.
package main

import (
	"context"
	"crypto/tls"
	"fmt"
	"io"
	"os"
	"time"

	"golang.org/x/net/quic"
)

func main() {
	ctx := context.Background()
	if os.Args[1] == "server" { // адрес cert key
		cert, err := tls.LoadX509KeyPair(os.Args[3], os.Args[4])
		check(err)
		e, err := quic.Listen("udp", os.Args[2], &quic.Config{TLSConfig: &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS13, NextProtos: []string{"h3"}}})
		check(err)
		for {
			c, err := e.Accept(ctx)
			check(err)
			go func() {
				s, err := c.AcceptStream(ctx)
				if err != nil {
					return
				}
				io.ReadAll(s)
				io.WriteString(s, c.RemoteAddr().Addr().Unmap().String())
				s.Close()
			}()
		}
	}
	// client адрес:порт имя
	ctx, stop := context.WithTimeout(ctx, 5*time.Second)
	defer stop()
	e, err := quic.Listen("udp", ":0", nil)
	check(err)
	c, err := e.Dial(ctx, "udp", os.Args[2], &quic.Config{TLSConfig: &tls.Config{ServerName: os.Args[3], InsecureSkipVerify: true, MinVersion: tls.VersionTLS13, NextProtos: []string{"h3"}}})
	check(err)
	s, err := c.NewStream(ctx)
	check(err)
	io.WriteString(s, "x")
	s.CloseWrite()
	s.SetReadContext(ctx)
	b, err := io.ReadAll(s)
	check(err)
	fmt.Println(string(b))
}

func check(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
