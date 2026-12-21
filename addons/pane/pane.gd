extends Node
# godot-pane · https://github.com/wyddy7/godot-pane · MIT
## Pane: the running game inside a browser tab (Claude Code's Browser pane, any browser on this machine).
## Add this file as an autoload and start the game with the user arg `--pane` or `--pane=<port>`:
##   godot --path . -- --pane=8099      then open http://127.0.0.1:8099
## The game's own window is minimised once the page is there; `--pane-window` leaves it up.
## Without `--pane` the node removes itself. It is a development tool: 127.0.0.1 only.
##
## One HTTP port serves the page, the next port up is a WebSocket. Frames go out as JPEG, at most IN_FLIGHT
## on their way: a slow page gets fewer frames, not a growing queue of old ones. Mouse, wheel and
## keys come back and enter through Input.parse_input_event, the path the system's own events take.
## The page carries a random token and the socket takes nothing before it, so another web page cannot drive the game.
## On macOS (4.7.2) the engine goes on drawing a minimised window; where it says it cannot, this node draws the frame.
## An agent that can run JavaScript in the tab has more than pixels: await pane.hold('KeyW', 1500), pane.tap('KeyF'),
## pane.look(dx, dy, ms) in game pixels, pane.state(). State = the scene path, the frame rate, and whatever the nodes in
## the group "pane" return from pane_state() -> Dictionary.
## Mouse look needs nothing from the game: while it holds MOUSE_MODE_CAPTURED, a click in the page locks the cursor
## there (Esc frees it). For that start it with addons/pane/run.sh, which gives it no window at all (Godot's embedded
## display, macOS): with a window of its own a capturing game takes the system's cursor, even minimised.
## Claude Code's Browser pane refuses the lock (its permission list has no pointerLock), so without it the page turns the
## head by itself: motion over the picture as usual, on and on while the pointer rests near an edge, and a two-finger
## swipe turns with no end at all. The same address in an ordinary browser locks the cursor.
## Sound is not streamed: it plays from the game.

const REFUSED: int = 4001
const REPLACED: int = 4000  # the close code that tells the old page not to come back
const DEFAULT_PORT: int = 8099
const JPEG_QUALITY: float = 0.85
const MAX_SIDE: int = 1600
## Frames on their way at once: 1 waits out a full round trip per frame (18 fps at 60), more only adds lag.
const IN_FLIGHT: int = 3
const BUTTONS: Array[MouseButton] = [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]
const KEYS: Dictionary[String, Key] = {"Space": KEY_SPACE, "Escape": KEY_ESCAPE, "Enter": KEY_ENTER, "Tab": KEY_TAB,
	"Backspace": KEY_BACKSPACE, "Delete": KEY_DELETE, "ArrowUp": KEY_UP, "ArrowDown": KEY_DOWN, "ArrowLeft": KEY_LEFT,
	"ArrowRight": KEY_RIGHT, "ShiftLeft": KEY_SHIFT, "ShiftRight": KEY_SHIFT, "ControlLeft": KEY_CTRL,
	"AltLeft": KEY_ALT, "Minus": KEY_MINUS, "Equal": KEY_EQUAL, "Comma": KEY_COMMA, "Period": KEY_PERIOD,
	"ControlRight": KEY_CTRL, "AltRight": KEY_ALT, "Quote": KEY_APOSTROPHE, "Backquote": KEY_QUOTELEFT,
	"BracketLeft": KEY_BRACKETLEFT, "BracketRight": KEY_BRACKETRIGHT, "Backslash": KEY_BACKSLASH, "Slash": KEY_SLASH,
	"Semicolon": KEY_SEMICOLON, "NumpadEnter": KEY_KP_ENTER, "NumpadAdd": KEY_KP_ADD, "NumpadSubtract": KEY_KP_SUBTRACT,
	"NumpadMultiply": KEY_KP_MULTIPLY, "NumpadDivide": KEY_KP_DIVIDE, "NumpadDecimal": KEY_KP_PERIOD}

var _http: TCPServer = TCPServer.new()
var _socket: TCPServer = TCPServer.new()
var _port: int = 0
var _token: String = ""
var _hide: bool = true
var _asks: Array[StreamPeerTCP] = []
var _peer: WebSocketPeer = null
var _others: Array[WebSocketPeer] = []  # not let in yet, or on their way out
var _credit: int = 0  # frames the page can still take
var _tasks: Array[Dictionary] = []  # {id, img, jpeg}: frames being packed, oldest first
var _grab_mouse: bool = false
var _held: int = 0  # the mouse button mask


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a == "--pane-window":
			_hide = false
		if a == "--pane" or a.begins_with("--pane="):
			_port = int(a.get_slice("=", 1)) if "=" in a else DEFAULT_PORT
	if _port <= 0:
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_token = Crypto.new().generate_random_bytes(16).hex_encode()
	if _http.listen(_port, "127.0.0.1") != OK or _socket.listen(_port + 1, "127.0.0.1") != OK:
		push_error("PANE port %d or %d is taken" % [_port, _port + 1])
		queue_free()
		return
	RenderingServer.frame_post_draw.connect(_grab)
	if Engine.max_fps == 0:
		Engine.max_fps = 60  # a windowless game has no screen to wait for
	print("PANE http://127.0.0.1:%d" % _port)


func _exit_tree() -> void:
	for job: Dictionary in _tasks:
		WorkerThreadPool.wait_for_task_completion(job["id"])


func _process(delta: float) -> void:
	_serve_page()
	_meet()
	if _peer == null:
		return
	_peer.poll()
	if _peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_release_all()
		_peer = null
		return
	while _peer.get_available_packet_count() > 0:
		_take(_peer.get_packet().get_string_from_utf8())
	while not _tasks.is_empty() and WorkerThreadPool.is_task_completed(_tasks[0]["id"]):
		var job: Dictionary = _tasks.pop_front()
		WorkerThreadPool.wait_for_task_completion(job["id"])
		if _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_peer.send(job["jpeg"])
			_peer.poll()
	var wants: bool = Input.mouse_mode in [Input.MOUSE_MODE_CAPTURED, Input.MOUSE_MODE_CONFINED_HIDDEN]
	if wants != _grab_mouse:
		_grab_mouse = wants
		_tell_grab()
	if not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false, delta)


## Newcomers wait here until they show the token; only then does one take the game over from the page before it.
func _meet() -> void:
	while _socket.is_connection_available():
		var p: WebSocketPeer = WebSocketPeer.new()
		p.outbound_buffer_size = 1 << 23
		p.accept_stream(_socket.take_connection())
		_others.append(p)
	for p: WebSocketPeer in _others.duplicate():
		p.poll()
		if p.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_others.erase(p)
		elif p.get_ready_state() == WebSocketPeer.STATE_OPEN and p.get_available_packet_count() > 0:
			var m: Variant = JSON.parse_string(p.get_packet().get_string_from_utf8())
			if not m is Dictionary or str((m as Dictionary).get("token", "")) != _token:
				p.close(REFUSED)
				continue
			_others.erase(p)
			_release_all()
			if _peer != null:
				_peer.close(REPLACED)
				_others.append(_peer)
			_peer = p
			_credit = IN_FLIGHT
			_tell_grab()
			if _hide:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)


func _serve_page() -> void:
	while _http.is_connection_available():
		_asks.append(_http.take_connection())
	for c: StreamPeerTCP in _asks.duplicate():
		c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_asks.erase(c)
		elif c.get_available_bytes() > 0:
			var ask: String = c.get_utf8_string(c.get_available_bytes())
			var found: bool = ask.begins_with("GET / ")
			var host_ok: bool = ("\r\nhost: 127.0.0.1:%d\r\n" % _port) in ask.to_lower() \
				or ("\r\nhost: localhost:%d\r\n" % _port) in ask.to_lower()  # a rebound domain name gets no token
			var body: PackedByteArray = PackedByteArray()
			if found and host_ok:
				body = PAGE.replace("%TOKEN%", _token).replace("%WS%", str(_port + 1)).to_utf8_buffer()
			c.put_data(("HTTP/1.1 %s\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\n" % [
				"200 OK" if not body.is_empty() else "404 Not Found", body.size()]
				+ "Cache-Control: no-store\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n").to_utf8_buffer())
			c.put_data(body)
			_asks.erase(c)


func _grab() -> void:
	if _credit <= 0 or _tasks.size() > 1:
		return
	_credit -= 1
	var img: Image = get_tree().root.get_texture().get_image()
	if img == null or img.is_empty():
		_credit += 1
		return
	var job: Dictionary = {"img": img}
	job["id"] = WorkerThreadPool.add_task(_encode.bind(job), true, "pane jpeg")
	_tasks.append(job)


func _encode(job: Dictionary) -> void:
	var img: Image = job["img"]
	var long: int = maxi(img.get_width(), img.get_height())
	if long > MAX_SIDE:
		var k: float = float(MAX_SIDE) / long
		img.resize(roundi(img.get_width() * k), roundi(img.get_height() * k), Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_RGB8)
	job["jpeg"] = img.save_jpg_to_buffer(JPEG_QUALITY)


func _take(text: String) -> void:
	var m: Variant = JSON.parse_string(text)
	if not m is Dictionary:
		return
	var d: Dictionary = m
	var at: Vector2 = Vector2(float(d.get("x", 0.0)), float(d.get("y", 0.0))) * Vector2(get_tree().root.size)
	match str(d.get("t", "")):
		"state":
			_peer.send_text(JSON.stringify({"id": d.get("id", 0), "state": _state()}))
		"drawn":
			_credit = mini(_credit + 1, IN_FLIGHT)
		"move":
			var mm: InputEventMouseMotion = InputEventMouseMotion.new()
			mm.position = at
			mm.global_position = at
			mm.relative = Vector2(float(d.get("dx", 0.0)), float(d.get("dy", 0.0))) * Vector2(get_tree().root.size)
			mm.button_mask = _held as MouseButtonMask
			Input.parse_input_event(mm)
		"button":
			_press(clampi(int(d.get("b", 0)), 0, 2), bool(d.get("down", false)), at)
		"wheel":
			for down: bool in [true, false]:
				var w: InputEventMouseButton = InputEventMouseButton.new()
				w.button_index = MOUSE_BUTTON_WHEEL_DOWN if float(d.get("dy", 0.0)) > 0.0 else MOUSE_BUTTON_WHEEL_UP
				w.pressed = down
				w.position = at
				w.global_position = at
				Input.parse_input_event(w)
		"key":
			_key(str(d.get("code", "")), str(d.get("key", "")), bool(d.get("down", false)), bool(d.get("echo", false)))


func _tell_grab() -> void:
	if _peer != null and _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_peer.send_text(JSON.stringify({"grab": _grab_mouse}))


func _state() -> Dictionary:
	var scene: Node = get_tree().current_scene
	var out: Dictionary = {"scene": scene.scene_file_path if scene != null else "", "fps": Engine.get_frames_per_second(),
		"paused": get_tree().paused, "size": [get_tree().root.size.x, get_tree().root.size.y]}
	for n: Node in get_tree().get_nodes_in_group("pane"):
		if n.has_method("pane_state"):
			out.merge(n.call("pane_state") as Dictionary, true)
	return out


func _press(b: int, down: bool, at: Vector2) -> void:
	var bit: int = 1 << (BUTTONS[b] - 1)
	_held = _held | bit if down else _held & ~bit
	var mb: InputEventMouseButton = InputEventMouseButton.new()
	mb.button_index = BUTTONS[b]
	mb.pressed = down
	mb.button_mask = _held as MouseButtonMask
	mb.position = at
	mb.global_position = at
	Input.parse_input_event(mb)


func _key(code: String, text: String, down: bool, echo: bool) -> void:
	var k: Key = KEYS.get(code, KEY_NONE)
	if k == KEY_NONE and code.length() == 7 and code.begins_with("Numpad"):
		k = (KEY_KP_0 + int(code[6])) as Key
	if k == KEY_NONE:  # KeyA, Digit1, F5
		k = OS.find_keycode_from_string(code.trim_prefix("Key").trim_prefix("Digit"))
	if k == KEY_NONE:
		return
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.unicode = text.unicode_at(0) if text.length() == 1 else 0
	ev.pressed = down
	ev.echo = echo
	Input.parse_input_event(ev)


## The page went away with a button down: the game must not keep it held.
func _release_all() -> void:
	for b: int in BUTTONS.size():
		if _held & (1 << (BUTTONS[b] - 1)):
			_press(b, false, Vector2.ZERO)


const PAGE: String = """<!doctype html><meta charset=utf-8><title>Game</title>
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
canvas.look{cursor:none}
canvas{width:100%;height:100%;object-fit:contain;display:block;outline:none;touch-action:none}</style>
<canvas tabindex=0 role=application aria-label="Game"></canvas>
<script>
const c=document.querySelector('canvas'),g=c.getContext('2d');let ws,last=null;
const send=m=>ws&&ws.readyState===1&&ws.send(JSON.stringify(m));
const asks=new Map(),rest=ms=>new Promise(r=>setTimeout(r,ms));let turn=0,grab=false;
const locked=()=>document.pointerLockElement===c;
const key=(code,down)=>send({t:'key',code,key:'',down});
const stats=window.pane={
 async hold(code,ms=500){for(const c of[code].flat())key(c,true);await rest(ms);for(const c of[code].flat())key(c,false)},
 tap(code){return this.hold(code,60)},
 async look(dx,dy=0,ms=300){const n=Math.max(1,Math.round(ms/16));for(let i=0;i<n;i++){
  send({t:'move',x:.5,y:.5,dx:dx/n/c.width,dy:dy/n/c.height});await rest(16)}},
 state(){return new Promise(r=>{asks.set(++turn,r);send({t:'state',id:turn});setTimeout(()=>{asks.delete(turn);r(null)},2000)})},
 frames:0,bytes:0,times:[]};  // for measuring: pane.frames, pane.times
function spot(e){if(locked())return{x:.5,y:.5};const r=c.getBoundingClientRect(),k=Math.min(r.width/c.width,r.height/c.height),
 w=c.width*k,h=c.height*k;return{x:(e.clientX-r.left-(r.width-w)/2)/w,y:(e.clientY-r.top-(r.height-h)/2)/h}}
function join(){ws=new WebSocket('ws://'+location.hostname+':%WS%');ws.binaryType='blob';
 ws.onopen=()=>send({token:'%TOKEN%'});
 ws.onmessage=async e=>{if(typeof e.data==='string'){const m=JSON.parse(e.data);if('grab'in m){grab=m.grab;if(!grab)document.exitPointerLock();return}asks.get(m.id)?.(m.state);asks.delete(m.id);return}
  const b=await createImageBitmap(e.data);
  if(c.width!==b.width||c.height!==b.height){c.width=b.width;c.height=b.height}
  g.drawImage(b,0,0);b.close();stats.frames++;stats.bytes+=e.data.size;stats.times.push(performance.now());
  if(stats.times.length>600)stats.times.shift();send({t:'drawn'})};
 ws.onclose=e=>{if(e.code!==4000)setTimeout(()=>location.reload(),1000)}}
join();
c.onclick=()=>{if(grab&&!locked())Promise.resolve(c.requestPointerLock()).catch(e=>pane.lockError=e.name)};
const turnBy=(x,y)=>{const r=c.getBoundingClientRect(),k=Math.min(r.width/c.width,r.height/c.height);
 send({t:'move',x:.5,y:.5,dx:x/k/c.width,dy:y/k/c.height})};
let edge=[0,0],back=0,noLock=false;
c.onpointermove=e=>{if(locked()){turnBy(e.movementX,e.movementY);last=null;return}
 const p=spot(e),w=c.getBoundingClientRect(),u=(e.clientX-w.left)/w.width;
 let dx=last?p.x-last.x:0,dy=last?p.y-last.y:0;last=p;
 if(grab){const push=(v,z)=>v<z?-((z-v)/z):v>1-z?(v-1+z)/z:0;
  edge=[push(u,.2),push(p.y,.16)];
  if(edge[0])back=Math.sign(edge[0]);            // coming back from an edge does not turn the head back
  if(back&&!edge[0]){if((u-.5)*back<=0)back=0;else if(dx*back<0)dx=0}
  send({t:'move',x:.5,y:.5,dx,dy});return}
 send({t:'move',...p,dx,dy})};
c.onpointerleave=()=>{edge=[0,0];last=null};
let then=0;(function spin(now){const d=Math.min(50,now-then||0);then=now;
 if(grab&&!locked()&&(edge[0]||edge[1]))turnBy(edge[0]*Math.abs(edge[0])*d*1.15,edge[1]*Math.abs(edge[1])*d*.55);
 requestAnimationFrame(spin)})(0);
c.onpointerdown=e=>{c.focus();try{c.setPointerCapture(e.pointerId)}catch(_){}
 send({t:'move',...spot(e)});send({t:'button',b:e.button,down:true,...spot(e)});e.preventDefault()};
c.onpointerup=c.onpointercancel=e=>send({t:'button',b:Math.max(0,e.button),down:false,...spot(e)});
c.oncontextmenu=e=>e.preventDefault();
c.addEventListener('wheel',e=>{if(grab&&!locked()){turnBy(e.deltaX*1.1,e.deltaY*.8);e.preventDefault();return}
 send({t:'wheel',dy:e.deltaY,...spot(e)});e.preventDefault()},{passive:false});
for(const n of['keydown','keyup'])addEventListener(n,e=>{if(e.metaKey)return;
 send({t:'key',code:e.code,key:e.key,down:n==='keydown',echo:e.repeat});e.preventDefault()});
c.focus();
</script>"""
