package bref_test

import (
	"github.com/citadellefr/bref"
	"github.com/citadellefr/bref/md"
	"github.com/citadellefr/trame"
)

var (
	_ func(trame.Store, bref.Options) *trame.Hub = bref.NewHub
	_ func(bref.Options) trame.Format            = bref.Format

	_ string = bref.Body
	_ string = bref.By
	_ string = bref.Thread
	_ string = bref.Msg

	_ = bref.Options{
		Options: trame.Options{},
		OnLinks: func(key string, added []bref.Link) {},
		OnSave:  func(key string, data []byte, authors []string) {},
	}
	_ = bref.Link{Dest: "", Text: "", Image: false, Form: md.LinkForm(0), By: ""}
)
