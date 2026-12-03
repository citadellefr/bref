package md_test

import "github.com/citadellefr/bref/md"

var (
	_ func(string) *md.Node               = md.Parse
	_ func(*md.Node) []*md.Node           = md.Links
	_ func(*md.Node) string               = md.HTML
	_ func(*md.Node) string               = md.Plain
	_ func(md.Renderer, *md.Node) string  = md.Renderer.HTML
	_ func(*md.Node, func(*md.Node) bool) = (*md.Node).Walk
	_ func(md.Kind) string                = md.Kind.String

	_ = md.Renderer{URL: func(link *md.Node) string { return "" }}
	_ = md.Span{Start: 0, End: 0}
	_ = md.Node{
		Kind: md.Kind(0), Span: md.Span{}, Marks: []md.Span{}, Children: []*md.Node{},
		Literal: "", Level: 0, Info: "", Ordered: false, Number: 0, Tight: false,
		Marker: 0, Task: md.Task(0), Align: []md.Align{}, Header: false,
		Dest: "", Title: "", URL: md.Span{}, Label: "", Form: md.LinkForm(0), Display: false,
	}
	_ md.Align    = md.Align(0)
	_ md.Task     = md.TaskNone
	_ md.LinkForm = md.LinkForm(0)
)
