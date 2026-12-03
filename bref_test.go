package bref

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/citadellefr/bref/md"
	"github.com/citadellefr/trame"
	"github.com/citadellefr/trame/ot"
	"github.com/citadellefr/trame/trametest"
)

func join(t *testing.T, h *trame.Hub, key string, info trame.Peer) (*trametest.Client, trametest.Frame, trametest.Frame) {
	t.Helper()
	return trametest.Join(t, func(c *trametest.Conn) error { return h.Serve(context.Background(), c, key, info) })
}

var fast = Options{Options: trame.Options{SaveDelay: 20 * time.Millisecond, SaveMaxDelay: 100 * time.Millisecond}}

func TestNotesAreEditedAndSavedAsTheyWereRead(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("# Title\r\n\r\nSome *text*")
	h := NewHub(store, fast)

	alice, _, doc := join(t, h, "n.md", trame.Peer{ID: "1", Client: "a"})
	if string(doc.D) != `[{"o":"new","id":"body","t":"text","k":"V","x":[{"i":"# Title\n\nSome *text*\n"}]}]` {
		t.Fatalf("doc = %s", doc.D)
	}
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":7},{"i":"!"}]}]}`)
	alice.Expect("ack")
	<-store.Saves
	if got := store.File("n.md"); got != "# Title!\r\n\r\nSome *text*" {
		t.Fatalf("saved %q", got)
	}
}

func TestNotesTakeNoAttributesButTheirAuthor(t *testing.T) {
	store := trametest.NewStore()
	h := NewHub(store, Options{})
	c, _, _ := join(t, h, "n.md", trame.Peer{ID: "1"})
	for _, op := range []string{
		`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"a","a":{"b":"1"}}]}]}`,
		`{"t":"op","n":2,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"a","a":{"by":"1","b":"1"}}]}]}`,
		`{"t":"op","n":3,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":1,"a":{"by":"1"}}]}]}`,
		`{"o":"set","id":"body","a":{"x":1}}`,
	} {
		c.Send(op)
	}
	for range 3 {
		if f := c.Expect("nack"); f.Error == "" {
			t.Fatalf("nack = %+v", f)
		}
	}
	c.Quiet()
}

func TestInsertionsAreSignedByTheirAuthor(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("ab")
	h := NewHub(store, Options{})
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Client: "a"})

	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"x","a":{"by":"1"}}]}]}`)
	alice.Expect("ack")
	alice.Send(`{"t":"op","n":2,"v":1,"d":[{"o":"txt","id":"body","x":[{"r":1},{"i":"y"},{"r":1},{"i":"z","a":{"by":"2"}}]}]}`)
	alice.Expect("ack")
	if f := alice.Expect("op"); f.SID != 0 || string(f.D) != `[{"o":"txt","id":"body","x":[{"r":1},{"r":1,"a":{"by":"1"}},{"r":1},{"r":1,"a":{"by":"1"}}]}]` {
		t.Fatalf("op = %s", f.D)
	}
	alice.Quiet()
}

func TestAddedLinksAreToldWithTheirAuthor(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("Ask [@Bob](user:2).\n")
	added := make(chan []Link, 4)
	opt := fast
	opt.OnLinks = func(key string, links []Link) {
		if key != "n.md" {
			t.Errorf("key %q", key)
		}
		added <- links
	}
	h := NewHub(store, opt)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Client: "a"})
	bob, _, _ := join(t, h, "n.md", trame.Peer{ID: "2", Client: "b"})
	alice.Expect("join")

	// Alice mentions Bob before his mention, Bob links a note; the server
	// signs both
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"[@Bob](user:2) "}]}]}`)
	alice.Expect("ack")
	alice.Expect("op")
	bob.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":19},{"i":" See [[Plan]]."}]}]}`)
	for _, f := range []string{"op", "op", "ack", "op"} {
		bob.Expect(f)
	}
	alice.Expect("op")
	alice.Expect("op")
	got := <-added
	want := []Link{
		{Dest: "user:2", Text: "@Bob", By: "1"},
		{Dest: "Plan", Text: "Plan", Form: md.LinkWiki, By: "2"},
	}
	if !slices.Equal(got, want) {
		t.Fatalf("added %+v", got)
	}
	<-store.Saves
	alice.Expect("saved")

	// a mention moved is not added again
	alice.Send(`{"t":"op","n":2,"v":4,"d":[{"o":"txt","id":"body","x":[{"d":15},{"r":1},{"i":"[@Bob](user:2) "}]}]}`)
	alice.Expect("ack")
	<-store.Saves
	select {
	case links := <-added:
		t.Fatalf("added %+v", links)
	default:
	}
}

func TestRejectedEditDoesNotPolluteOnSave(t *testing.T) {
	// Check alone must not record editors.
	doc, f, err := Format(Options{})("n.md", []byte("hi"))
	if err != nil {
		t.Fatal(err)
	}
	if err := f.Check(doc, ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Insert: "x"}}}}, trame.Peer{ID: "ghost"}); err != nil {
		t.Fatal(err)
	}
	if got := f.(*note).editors; len(got) != 0 {
		t.Fatalf("Check recorded editors: %v", got)
	}

	store := trametest.NewStore()
	store.Data["n.md"] = []byte("hello") // doc.Len() == 7
	saved := make(chan []string, 8)
	opt := fast
	opt.MaxLength = 10
	opt.OnSave = func(_ string, _ []byte, authors []string) { saved <- authors }
	h := NewHub(store, opt)

	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})
	bob, _, _ := join(t, h, "n.md", trame.Peer{ID: "2", Name: "Bob", Client: "b"})
	alice.Expect("join")

	// Bob passes Check but exceeds MaxLength: rejected and must not appear in OnSave.
	bob.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":"123456"}]}]}`)
	if f := bob.Expect("nack"); f.Error == "" {
		t.Fatalf("expected MaxLength nack, got %+v", f)
	}

	// Alice makes an accepted edit.
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":5},{"i":"!"}]}]}`)
	alice.Expect("ack")
	alice.Expect("op")
	bob.Expect("op")
	bob.Expect("op")
	if got := <-saved; !slices.Equal(got, []string{"1"}) {
		t.Fatalf("authors after rejected edit = %v, want [1]", got)
	}
	<-store.Saves
	alice.Expect("saved")
	bob.Expect("saved")

	// Delete-only edit (no follow-up edit emitted) still records its editor.
	bob.Send(`{"t":"op","n":2,"v":2,"d":[{"o":"txt","id":"body","x":[{"r":5},{"d":1}]}]}`)
	bob.Expect("ack")
	alice.Expect("op")
	if got := <-saved; !slices.Equal(got, []string{"2"}) {
		t.Fatalf("authors after delete = %v, want [2]", got)
	}
	<-store.Saves
	alice.Expect("saved")
	bob.Expect("saved")

	// Comment-only edit (does not touch Body) still records its editor.
	alice.Send(`{"t":"op","n":2,"v":3,"d":[` + newThread + `]}`)
	alice.Expect("ack")
	alice.Expect("op")
	bob.Expect("op")
	bob.Expect("op")
	if got := <-saved; !slices.Equal(got, []string{"1"}) {
		t.Fatalf("authors after thread creation = %v, want [1]", got)
	}
	<-store.Saves
	alice.Expect("saved")
	bob.Expect("saved")

	// Resolving a thread (neither touches Body nor emits more) still records its editor.
	bob.Send(`{"t":"op","n":3,"v":5,"d":[{"o":"set","id":"t1","a":{"done":true}}]}`)
	bob.Expect("ack")
	alice.Expect("op")
	if got := <-saved; !slices.Equal(got, []string{"2"}) {
		t.Fatalf("authors after resolve = %v, want [2]", got)
	}
	<-store.Saves
	alice.Expect("saved")
	bob.Expect("saved")
}

func TestFailedSaveKeepsAuthorsAndLinks(t *testing.T) {
	var saves [][]string
	var links [][]Link
	opt := Options{
		OnSave:  func(_ string, _ []byte, authors []string) { saves = append(saves, authors) },
		OnLinks: func(_ string, added []Link) { links = append(links, added) },
	}
	doc, f, err := Format(opt)("n.md", []byte("Hello"))
	if err != nil {
		t.Fatal(err)
	}
	follow := f.(trame.Follower)
	edit := func(at int, text, id string) {
		e := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: at}, {Insert: text}}}}
		if err := doc.Apply(e); err != nil {
			t.Fatal(err)
		}
		follow.Follow(doc, e, nil, trame.Peer{ID: id})
	}

	edit(5, " [[A]]", "1")
	if _, err := f.Encode(doc.Clone()); err != nil {
		t.Fatal(err)
	}
	if len(saves)+len(links) != 0 {
		t.Fatalf("Encode told the host: saves %v, links %v", saves, links)
	}

	edit(11, " [[B]]", "2")
	clone := doc.Clone()
	data, err := f.Encode(clone)
	if err != nil {
		t.Fatal(err)
	}
	f.(trame.SavedFile).Saved(clone, data)
	if want := [][]string{{"1", "2"}}; !slices.EqualFunc(saves, want, slices.Equal) {
		t.Fatalf("authors = %v, want %v", saves, want)
	}
	want := []Link{
		{Dest: "A", Text: "A", Form: md.LinkWiki, By: "1"},
		{Dest: "B", Text: "B", Form: md.LinkWiki, By: "2"},
	}
	if len(links) != 1 || !slices.Equal(links[0], want) {
		t.Fatalf("links = %+v, want %+v", links, want)
	}
}

func TestStoreFailureDoesNotLoseAuthorsNorLinks(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("Hello")
	saved := make(chan []string, 4)
	added := make(chan []Link, 4)
	opt := fast
	opt.OnSave = func(_ string, _ []byte, authors []string) { saved <- authors }
	opt.OnLinks = func(_ string, links []Link) { added <- links }
	h := NewHub(store, opt)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Client: "a"})

	store.Fail(errors.New("disk full"))
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":5},{"i":" [[A]]"}]}]}`)
	alice.Expect("ack")
	<-store.Saves
	select {
	case a := <-saved:
		t.Fatalf("OnSave after a failed save: %v", a)
	case l := <-added:
		t.Fatalf("OnLinks after a failed save: %+v", l)
	default:
	}

	store.Fail(nil)
	<-store.Saves
	if got := <-saved; !slices.Equal(got, []string{"1"}) {
		t.Fatalf("authors = %v, want [1]", got)
	}
	want := []Link{{Dest: "A", Text: "A", Form: md.LinkWiki, By: "1"}}
	if got := <-added; !slices.Equal(got, want) {
		t.Fatalf("links = %+v, want %+v", got, want)
	}
}

func TestCommentOnlyEditDoesNotReparseLinks(t *testing.T) {
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("See [[Plan]] and [@Bob](user:2).\n")
	added := make(chan []Link, 8)
	opt := fast
	opt.OnLinks = func(_ string, links []Link) { added <- links }

	var opened *note
	base := Format(opt)
	wrapped := func(key string, data []byte) (*ot.Tree, trame.File, error) {
		doc, f, err := base(key, data)
		if err == nil {
			opened = f.(*note)
		}
		return doc, f, err
	}
	h := trame.NewHub(store, wrapped, fast.Options)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})

	clearSeen := func() {
		opened.mu.Lock()
		opened.links = map[linkKey]int{}
		opened.mu.Unlock()
	}
	assertNoReparse := func(step string) {
		t.Helper()
		select {
		case links := <-added:
			t.Fatalf("%s: unexpected OnLinks %+v", step, links)
		default:
		}
		opened.mu.Lock()
		n := len(opened.links)
		opened.mu.Unlock()
		if n != 0 {
			t.Fatalf("%s: report re-parsed body (links len = %d)", step, n)
		}
	}

	// Clearing opened.links makes any unnecessary md.Parse immediately observable
	// via both opened.links repopulation and a false OnLinks call.
	clearSeen()

	// Anchored comment creation touches Body attributes only (Retain + c.t1), not Body text.
	alice.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":4},{"r":8,"a":{"c.t1":"1"}}]},` + newThread + `]}`)
	alice.Expect("ack")
	alice.Expect("op")
	<-store.Saves
	alice.Expect("saved")
	assertNoReparse("anchored comment")

	// Comment reply does not touch Body.
	alice.Send(`{"t":"op","n":2,"v":2,"d":[{"o":"new","id":"m2","t":"msg","p":"t1","k":"W","a":{"by":"1","name":"Alice","text":"More"}}]}`)
	alice.Expect("ack")
	alice.Expect("op")
	<-store.Saves
	alice.Expect("saved")
	assertNoReparse("comment reply")

	// Resolving thread does not touch Body.
	alice.Send(`{"t":"op","n":3,"v":4,"d":[{"o":"set","id":"t1","a":{"done":true}}]}`)
	alice.Expect("ack")
	<-store.Saves
	alice.Expect("saved")
	assertNoReparse("comment resolve")

	// Restore initial link baseline, then edit Body to verify OnLinks still fires.
	opened.mu.Lock()
	opened.links = map[linkKey]int{{dest: "Plan"}: 1, {dest: "user:2"}: 1}
	opened.mu.Unlock()

	alice.Send(`{"t":"op","n":4,"v":5,"d":[{"o":"txt","id":"body","x":[{"r":32},{"i":" [[Next]]"}]}]}`)
	alice.Expect("ack")
	alice.Expect("op")
	got := <-added
	want := []Link{{Dest: "Next", Text: "Next", Form: md.LinkWiki, By: "1"}}
	if !slices.Equal(got, want) {
		t.Fatalf("added = %+v, want %+v", got, want)
	}
	<-store.Saves
	alice.Expect("saved")

	// Comment-only edit after a body edit must also skip re-parsing.
	clearSeen()
	alice.Send(`{"t":"op","n":5,"v":7,"d":[{"o":"set","id":"t1","a":{"done":null}}]}`)
	alice.Expect("ack")
	<-store.Saves
	alice.Expect("saved")
	assertNoReparse("comment reopen after body edit")
}

func TestReportDoesNotDropEditBetweenCloneAndEncode(t *testing.T) {
	var all []Link
	opt := Options{OnLinks: func(_ string, links []Link) { all = append(all, links...) }}
	doc, f, err := Format(opt)("n.md", []byte("Hello"))
	if err != nil {
		t.Fatal(err)
	}
	follow := f.(trame.Follower)

	e1 := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: 5}, {Insert: " [[A]]"}}}}
	if err := doc.Apply(e1); err != nil {
		t.Fatal(err)
	}
	follow.Follow(doc, e1, nil, trame.Peer{ID: "1"})
	doc1 := doc.Clone()

	// Second body edit runs Follow before Encode(doc1) clears bodyDirty.
	e2 := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: 11}, {Insert: " [[B]]"}}}}
	if err := doc.Apply(e2); err != nil {
		t.Fatal(err)
	}
	follow.Follow(doc, e2, nil, trame.Peer{ID: "2"})
	doc2 := doc.Clone()

	for _, d := range []*ot.Tree{doc1, doc2} {
		data, err := f.Encode(d)
		if err != nil {
			t.Fatal(err)
		}
		f.(trame.SavedFile).Saved(d, data)
	}
	want := []Link{
		{Dest: "A", Text: "A", Form: md.LinkWiki, By: "1"},
		{Dest: "B", Text: "B", Form: md.LinkWiki, By: "2"},
	}
	if !slices.Equal(all, want) {
		t.Fatalf("links = %+v, want %+v", all, want)
	}
}

func TestFormatInGenericHub(t *testing.T) {
	store := trametest.NewStore()
	store.Data["note.md"] = []byte("Hi")
	store.Data["plain.txt"] = []byte("Raw")

	linksCh := make(chan []Link, 4)
	type saveEvent struct {
		key     string
		data    string
		authors []string
	}
	savesCh := make(chan saveEvent, 4)

	noteOpt := Options{
		Options: trame.Options{SaveDelay: time.Hour, SaveMaxDelay: time.Hour},
		OnLinks: func(key string, links []Link) {
			if key != "note.md" {
				t.Errorf("OnLinks key = %q", key)
			}
			linksCh <- links
		},
		OnSave: func(key string, data []byte, authors []string) {
			savesCh <- saveEvent{key, string(data), authors}
		},
	}
	noteFmt := Format(noteOpt)
	dispatch := func(key string, data []byte) (*ot.Tree, trame.File, error) {
		if strings.HasSuffix(key, ".md") {
			return noteFmt(key, data)
		}
		return trame.Text(key, data)
	}
	h := trame.NewHub(store, dispatch, fast.Options)

	mdPeer, _, _ := join(t, h, "note.md", trame.Peer{ID: "1", Client: "a"})
	mdPeer.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":2},{"i":" [[Target]]"}]}]}`)
	mdPeer.Expect("ack")
	mdPeer.Expect("op")

	gotLinks := <-linksCh
	wantLinks := []Link{{Dest: "Target", Text: "Target", Form: md.LinkWiki, By: "1"}}
	if !slices.Equal(gotLinks, wantLinks) {
		t.Fatalf("OnLinks = %+v, want %+v", gotLinks, wantLinks)
	}
	gotSave := <-savesCh
	if gotSave.key != "note.md" || gotSave.data != "Hi [[Target]]" || !slices.Equal(gotSave.authors, []string{"1"}) {
		t.Fatalf("OnSave = %+v", gotSave)
	}
	<-store.Saves
	mdPeer.Expect("saved")

	txtPeer, _, _ := join(t, h, "plain.txt", trame.Peer{ID: "2", Client: "b"})
	txtPeer.Send(`{"t":"op","n":1,"v":0,"d":[{"o":"txt","id":"body","x":[{"r":3},{"i":"!"}]}]}`)
	txtPeer.Expect("ack")
	<-store.Saves
	txtPeer.Expect("saved")
	if got := store.File("plain.txt"); got != "Raw!" {
		t.Fatalf("plain.txt = %q", got)
	}
	select {
	case s := <-savesCh:
		t.Fatalf("unexpected OnSave for non-note: %+v", s)
	case l := <-linksCh:
		t.Fatalf("unexpected OnLinks for non-note: %+v", l)
	default:
	}
}

func TestConcurrentEdits(t *testing.T) {
	const (
		numPeers     = 4
		editsPerPeer = 16
	)
	store := trametest.NewStore()
	store.Data["n.md"] = []byte("Start\n")

	var mu sync.Mutex
	seenLinks := map[string]string{}
	seenAuthors := map[string]bool{}

	opt := Options{
		Options: trame.Options{SaveDelay: time.Millisecond, SaveMaxDelay: 2 * time.Millisecond},
		OnLinks: func(key string, links []Link) {
			if key != "n.md" {
				t.Errorf("OnLinks key = %q", key)
			}
			mu.Lock()
			for _, l := range links {
				seenLinks[l.Dest] = l.By
			}
			mu.Unlock()
		},
		OnSave: func(_ string, _ []byte, authors []string) {
			mu.Lock()
			for _, a := range authors {
				seenAuthors[a] = true
			}
			mu.Unlock()
		},
	}
	h := NewHub(store, opt)

	stop := make(chan struct{})
	var bg sync.WaitGroup
	bg.Go(func() {
		for {
			select {
			case <-store.Saves:
			case <-stop:
				return
			}
		}
	})

	clients := make([]*trametest.Client, numPeers)
	for p := range numPeers {
		id := fmt.Sprintf("u%d", p)
		c, _, _ := join(t, h, "n.md", trame.Peer{ID: id, Name: id, Client: id})
		clients[p] = c
	}

	start := make(chan struct{})
	acked := make([]chan struct{}, numPeers)
	for p := range numPeers {
		acked[p] = make(chan struct{})
		c := clients[p]
		wantAcks := editsPerPeer + 2
		bg.Go(func() {
			got := 0
			for {
				select {
				case raw := <-c.Conn.Out:
					var f trametest.Frame
					if err := json.Unmarshal(raw, &f); err != nil {
						t.Errorf("invalid frame: %v", err)
						return
					}
					if f.T == "nack" {
						t.Errorf("unexpected nack for u%d: %+v", p, f)
						return
					}
					if f.T == "ack" {
						got++
						if got == wantAcks {
							close(acked[p])
						}
					}
				case <-stop:
					return
				}
			}
		})
		bg.Go(func() {
			<-start
			id := fmt.Sprintf("u%d", p)
			var n uint64
			for i := range editsPerPeer {
				if i > 0 && i%4 == 0 {
					time.Sleep(time.Millisecond)
				}
				n++
				c.Send(fmt.Sprintf(`{"t":"op","n":%d,"v":0,"d":[{"o":"txt","id":"body","x":[{"i":" [[link-%s-%d]]"}]}]}`, n, id, i))
			}
			n++
			c.Send(fmt.Sprintf(`{"t":"op","n":%d,"v":0,"d":[{"o":"new","id":"t%d","t":"thread","k":"V"},{"o":"new","id":"m%d","t":"msg","p":"t%d","k":"V","a":{"by":%q,"name":%q,"text":"ok"}}]}`, n, p, p, p, id, id))
			n++
			c.Send(fmt.Sprintf(`{"t":"op","n":%d,"v":0,"d":[{"o":"set","id":"t%d","a":{"done":true}}]}`, n, p))
		})
	}
	close(start)

	for p := range numPeers {
		select {
		case <-acked[p]:
		case <-time.After(5 * time.Second):
			t.Fatalf("peer u%d timed out waiting for acks", p)
		}
	}
	if err := h.Close(context.Background()); err != nil {
		t.Fatal(err)
	}
	close(stop)
	bg.Wait()

	final := store.File("n.md")
	mu.Lock()
	defer mu.Unlock()
	for p := range numPeers {
		id := fmt.Sprintf("u%d", p)
		if !seenAuthors[id] {
			t.Errorf("author %s missing from OnSave: %v", id, seenAuthors)
		}
		for i := range editsPerPeer {
			dest := fmt.Sprintf("link-%s-%d", id, i)
			if !strings.Contains(final, "[["+dest+"]]") {
				t.Errorf("final note missing %s", dest)
			}
			if gotBy, ok := seenLinks[dest]; !ok || gotBy != id {
				t.Errorf("link %s: reported=%v by=%q, want by=%q", dest, ok, gotBy, id)
			}
		}
	}

	rawMeta, err := store.LoadMeta(context.Background(), "n.md")
	if err != nil {
		t.Fatal(err)
	}
	var m metaNote
	if err := json.Unmarshal(rawMeta, &m); err != nil {
		t.Fatal(err)
	}
	if len(m.Threads) != numPeers {
		t.Fatalf("threads = %d, want %d", len(m.Threads), numPeers)
	}
	for _, th := range m.Threads {
		if !th.Done {
			t.Errorf("thread %s not resolved", th.ID)
		}
	}
}

func TestByteForBytePreservation(t *testing.T) {
	const bom = "\xef\xbb\xbf"
	for _, tc := range []struct {
		name string
		raw  []byte
	}{
		{"bom_crlf", []byte(bom + "# Title\r\n\r\nLine two")},
		{"bom_crlf_trailing", []byte(bom + "# Title\r\nLine two\r\n")},
		{"bom_lf", []byte(bom + "# Title\n\nLine two\n")},
		{"crlf", []byte("a\r\nb\r\n")},
		{"lf", []byte("a\nb")},
		{"empty", []byte("")},
		{"bom_only", []byte(bom)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			doc, f, err := Format(Options{})("n.md", tc.raw)
			if err != nil {
				t.Fatal(err)
			}
			got, err := f.Encode(doc)
			if err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(got, tc.raw) {
				t.Fatalf("round-trip = %q, want %q", got, tc.raw)
			}
		})
	}

	raw := []byte(bom + "# Title\r\nLine two\r\n")
	store := trametest.NewStore()
	store.Data["n.md"] = slices.Clone(raw)
	h := NewHub(store, fast)
	alice, _, _ := join(t, h, "n.md", trame.Peer{ID: "1", Name: "Alice", Client: "a"})

	alice.Send(`{"t":"op","n":1,"v":0,"d":[` + newThread + `]}`)
	alice.Expect("ack")
	alice.Expect("op")
	<-store.Saves
	alice.Expect("saved")
	if got := []byte(store.File("n.md")); !bytes.Equal(got, raw) {
		t.Fatalf("after comment = %q, want %q", got, raw)
	}

	alice.Send(`{"t":"op","n":2,"v":2,"d":[{"o":"txt","id":"body","x":[{"r":7},{"i":"!\nInserted"}]}]}`)
	alice.Expect("ack")
	alice.Expect("op")
	<-store.Saves
	alice.Expect("saved")
	want := []byte(bom + "# Title!\r\nInserted\r\nLine two\r\n")
	if got := []byte(store.File("n.md")); !bytes.Equal(got, want) {
		t.Fatalf("after edit = %q, want %q", got, want)
	}
}

func TestAuthorsDefensiveNilBody(t *testing.T) {
	if text, rs := authors(nil); text != "" || rs != nil {
		t.Fatalf("authors(nil) = %q, %v", text, rs)
	}
	if text, rs := authors(&ot.Tree{}); text != "" || rs != nil {
		t.Fatalf("authors(empty) = %q, %v", text, rs)
	}
	doc, err := ot.NewTree(ot.Edit{{Op: ot.OpNew, ID: Body, Type: "text", Key: "V"}})
	if err != nil {
		t.Fatal(err)
	}
	if text, rs := authors(doc); text != "" || rs != nil {
		t.Fatalf("authors(nil Text) = %q, %v", text, rs)
	}
}

func TestOnSaveDeliversTheAuthorsFrozenAtEncode(t *testing.T) {
	var saves [][]string
	opt := Options{OnSave: func(_ string, _ []byte, authors []string) { saves = append(saves, authors) }}
	doc, f, err := Format(opt)("n.md", []byte("Hello"))
	if err != nil {
		t.Fatal(err)
	}
	follow := f.(trame.Follower)
	edit := func(at int, text, id string) {
		e := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: at}, {Insert: text}}}}
		if err := doc.Apply(e); err != nil {
			t.Fatal(err)
		}
		follow.Follow(doc, e, nil, trame.Peer{ID: id})
	}
	save := func(clone *ot.Tree, data []byte) { f.(trame.SavedFile).Saved(clone, data) }

	edit(5, "!", "1")
	clone := doc.Clone()
	data, err := f.Encode(clone)
	if err != nil {
		t.Fatal(err)
	}
	edit(6, "?", "2")
	save(clone, data)
	if want := [][]string{{"1"}}; !slices.EqualFunc(saves, want, slices.Equal) {
		t.Fatalf("authors = %v, want %v", saves, want)
	}

	clone = doc.Clone()
	if data, err = f.Encode(clone); err != nil {
		t.Fatal(err)
	}
	save(clone, data)
	if want := [][]string{{"1"}, {"2"}}; !slices.EqualFunc(saves, want, slices.Equal) {
		t.Fatalf("authors = %v, want %v", saves, want)
	}
}

func TestOnSaveJoinsTheAuthorsOfAFailedSave(t *testing.T) {
	var saves [][]string
	opt := Options{OnSave: func(_ string, _ []byte, authors []string) { saves = append(saves, authors) }}
	doc, f, err := Format(opt)("n.md", []byte("Hello"))
	if err != nil {
		t.Fatal(err)
	}
	follow := f.(trame.Follower)
	edit := func(at int, text, id string) {
		e := ot.Edit{{Op: ot.OpTxt, ID: Body, Text: ot.Delta{{Retain: at}, {Insert: text}}}}
		if err := doc.Apply(e); err != nil {
			t.Fatal(err)
		}
		follow.Follow(doc, e, nil, trame.Peer{ID: id})
	}

	edit(5, "!", "1")
	if _, err := f.Encode(doc.Clone()); err != nil {
		t.Fatal(err)
	}
	edit(6, "?", "2")
	clone := doc.Clone()
	data, err := f.Encode(clone)
	if err != nil {
		t.Fatal(err)
	}
	f.(trame.SavedFile).Saved(clone, data)
	if want := [][]string{{"1", "2"}}; !slices.EqualFunc(saves, want, slices.Equal) {
		t.Fatalf("authors = %v, want %v", saves, want)
	}
}
