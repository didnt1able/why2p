package desktop

import (
	"fmt"
	"os"
	"sync"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"
	"github.com/godbus/dbus/v5/prop"
)

// Tray is a StatusNotifierItem with a graceful no-op fallback.
type Tray struct {
	mu        sync.Mutex
	conn      *dbus.Conn
	name      string
	available bool
	status    string
	actions   chan string
}

func NewTray() *Tray {
	return &Tray{status: "Passive", actions: make(chan string, 16)}
}

func (t *Tray) Available() bool {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.available
}

func (t *Tray) Actions() <-chan string { return t.actions }

func (t *Tray) Push(action string) {
	select {
	case t.actions <- action:
	default:
	}
}

func (t *Tray) SetStatus(status string) {
	t.mu.Lock()
	t.status = status
	conn := t.conn
	t.mu.Unlock()
	if conn != nil {
		_ = conn.Emit("/StatusNotifierItem", "org.kde.StatusNotifierItem.NewStatus", status)
	}
}

func (t *Tray) Start() {
	if os.Getenv("DBUS_SESSION_BUS_ADDRESS") == "" && os.Getenv("DISPLAY") == "" && os.Getenv("WAYLAND_DISPLAY") == "" {
		return
	}
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return
	}
	name := fmt.Sprintf("org.kde.StatusNotifierItem-%d-1", os.Getpid())
	reply, err := conn.RequestName(name, dbus.NameFlagDoNotQueue)
	if err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		_ = conn.Close()
		return
	}
	item := &sni{tray: t}
	menu := &dbusMenu{tray: t}
	if err := conn.Export(item, "/StatusNotifierItem", "org.kde.StatusNotifierItem"); err != nil {
		_ = conn.Close()
		return
	}
	if err := conn.Export(menu, "/MenuBar", "com.canonical.dbusmenu"); err != nil {
		_ = conn.Close()
		return
	}
	node := `<node>
	<interface name="org.kde.StatusNotifierItem">
		<method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
		<method name="SecondaryActivate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
		<method name="ContextMenu"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
		<method name="Scroll"><arg type="i" direction="in"/><arg type="s" direction="in"/></method>
		<property name="Category" type="s" access="read"/>
		<property name="Id" type="s" access="read"/>
		<property name="Title" type="s" access="read"/>
		<property name="Status" type="s" access="read"/>
		<property name="IconName" type="s" access="read"/>
		<property name="Menu" type="o" access="read"/>
		<property name="ItemIsMenu" type="b" access="read"/>
	</interface>
</node>`
	_ = conn.Export(introspect.Introspectable(node), "/StatusNotifierItem", "org.freedesktop.DBus.Introspectable")
	_, _ = prop.Export(conn, "/StatusNotifierItem", map[string]map[string]*prop.Prop{
		"org.kde.StatusNotifierItem": {
			"Category":   {Value: "ApplicationStatus", Writable: false, Emit: prop.EmitTrue},
			"Id":         {Value: "i2pd-desktop", Writable: false, Emit: prop.EmitTrue},
			"Title":      {Value: "I2P Desktop", Writable: false, Emit: prop.EmitTrue},
			"Status":     {Value: "Active", Writable: true, Emit: prop.EmitTrue, Callback: func(c *prop.Change) *dbus.Error { return nil }},
			"IconName":   {Value: "network-vpn", Writable: false, Emit: prop.EmitTrue},
			"Menu":       {Value: dbus.ObjectPath("/MenuBar"), Writable: false, Emit: prop.EmitTrue},
			"ItemIsMenu": {Value: false, Writable: false, Emit: prop.EmitTrue},
		},
	})
	watcher := conn.Object("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher")
	if call := watcher.Call("org.kde.StatusNotifierWatcher.RegisterStatusNotifierItem", 0, name); call.Err != nil {
		_ = conn.Close()
		return
	}
	t.mu.Lock()
	t.conn = conn
	t.name = name
	t.available = true
	t.mu.Unlock()
}

func (t *Tray) Close() {
	t.mu.Lock()
	conn := t.conn
	name := t.name
	t.conn = nil
	t.name = ""
	t.available = false
	t.mu.Unlock()
	if conn == nil {
		return
	}
	if name != "" {
		_, _ = conn.ReleaseName(name)
	}
	_ = conn.Close()
}

type sni struct{ tray *Tray }

func (s *sni) Activate(x, y int32) *dbus.Error {
	s.tray.Push("show")
	return nil
}
func (s *sni) SecondaryActivate(x, y int32) *dbus.Error {
	s.tray.Push("toggle")
	return nil
}
func (s *sni) ContextMenu(x, y int32) *dbus.Error { return nil }
func (s *sni) Scroll(delta int32, orientation string) *dbus.Error {
	return nil
}

type dbusMenu struct{ tray *Tray }

func (m *dbusMenu) GetLayout(parentId int32, recursionDepth int32, propertyNames []string) (uint32, menuItem, *dbus.Error) {
	children := []dbus.Variant{
		dbus.MakeVariant(menuItem{Id: 1, Props: map[string]dbus.Variant{"label": dbus.MakeVariant("Show / Hide"), "enabled": dbus.MakeVariant(true)}}),
		dbus.MakeVariant(menuItem{Id: 2, Props: map[string]dbus.Variant{"label": dbus.MakeVariant("Router status"), "enabled": dbus.MakeVariant(true)}}),
		dbus.MakeVariant(menuItem{Id: 3, Props: map[string]dbus.Variant{"label": dbus.MakeVariant("Start router"), "enabled": dbus.MakeVariant(true)}}),
		dbus.MakeVariant(menuItem{Id: 4, Props: map[string]dbus.Variant{"label": dbus.MakeVariant("Stop router"), "enabled": dbus.MakeVariant(true)}}),
		dbus.MakeVariant(menuItem{Id: 5, Props: map[string]dbus.Variant{"label": dbus.MakeVariant("Launch I2P Browser"), "enabled": dbus.MakeVariant(true)}}),
		dbus.MakeVariant(menuItem{Id: 6, Props: map[string]dbus.Variant{"type": dbus.MakeVariant("separator")}}),
		dbus.MakeVariant(menuItem{Id: 7, Props: map[string]dbus.Variant{"label": dbus.MakeVariant("Quit"), "enabled": dbus.MakeVariant(true)}}),
	}
	return 1, menuItem{Id: 0, Props: map[string]dbus.Variant{"children-display": dbus.MakeVariant("submenu")}, Children: children}, nil
}

func (m *dbusMenu) GetGroupProperties(ids []int32, propertyNames []string) ([]menuProps, *dbus.Error) {
	return []menuProps{}, nil
}

func (m *dbusMenu) Event(id int32, eventId string, data dbus.Variant, timestamp uint32) *dbus.Error {
	if eventId != "clicked" {
		return nil
	}
	switch id {
	case 1:
		m.tray.Push("toggle")
	case 2:
		m.tray.Push("status")
	case 3:
		m.tray.Push("start")
	case 4:
		m.tray.Push("stop")
	case 5:
		m.tray.Push("browser")
	case 7:
		m.tray.Push("quit")
		go m.tray.Close()
	}
	return nil
}

func (m *dbusMenu) AboutToShow(id int32) (bool, *dbus.Error) { return false, nil }

type menuItem struct {
	Id       int32
	Props    map[string]dbus.Variant
	Children []dbus.Variant
}

type menuProps struct {
	Id    int32
	Props map[string]dbus.Variant
}
