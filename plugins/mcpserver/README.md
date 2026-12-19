# mcpserver

An MCP (Model Context Protocol) server that lets an AI client, such as Claude Code, control rigeda. It serves HTTP on
this computer only (`http://127.0.0.1:8765/mcp`). Comes with rigeda.

## Connect Claude Code

1. The server starts with rigeda (setting `autoStart`).
2. Open Tools > MCP server > Start, stop, connect and copy the `claude mcp add ...` command.
3. Run it in a terminal. Claude Code can now open schematics, place parts, wire, label, simulate, read waveforms and
   take screenshots. Each change is one undo step.

That window also has a Start/Stop button and the list of calls coming in.

Every request needs a token (`Authorization: Bearer <token>`). There are two, made once and kept in the settings:
`token` gives the editing tools; `adminToken` gives them and `run_lua` too: Lua with the whole API, files included.
Use the second command only when you want that.

## The tools

| Tool | What it does |
|---|---|
| `status` | rigeda's version, the project and the open schematic |
| `list_components` | the components of the libraries |
| `open_schematic`, `get_schematic` | open a schematic; its parts, wires, nets and labels |
| `place`, `turn`, `move`, `delete` | parts |
| `wire`, `label` | wires and net names |
| `set_property` | a part's property |
| `undo`, `redo`, `save` | |
| `netlist` | the ngspice netlist and its problems |
| `simulate` | ngspice, in the background (the call is answered when it ends) |
| `simulate_switchcap` | the switchcap plugin's analyses, when it is loaded |
| `get_signal` | a signal of the last simulation |
| `screenshot` | a picture of the schematic |
| `run_lua` | Lua (the admin token only) |

## Settings

| Setting | What it is |
|---|---|
| `port` | `8765` |
| `autoStart` | `true`: the server starts when the plugin loads |
| `token`, `adminToken` | made when missing |

## From Lua

```lua
local mcp = rigeda.plugins.get("mcpserver")
mcp.running()
mcp.command()                         -- the claude mcp add command
mcp.call("get_schematic", {})         -- a tool, without a client
```

Every function: the [API](#api) below. More:
[Connecting an AI](https://rigeda.org/docs/Connecting_an_AI.html).

<!-- API -->

## API

Made from the comments in the source (the same text `help("mcpserver")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local mcpserver = rigeda.plugins.get("mcpserver")
```

* `mcpserver.call(name, args[, admin])`: runs a tool: its MCP result {content = {...}, isError = }, or nil for no such tool. A tool that answers later gives a later object: later:wait() waits for its result
* `mcpserver.command([admin])`: the claude mcp add command
* `mcpserver.handle(body[, admin])`: a request body (JSON-RPC text) to the response body (nil for notifications only); admin: the request came with the admin token
* `mcpserver.later(start)`: what a tool's run returns to answer later: start(reply) begins the work; reply(content) or reply(nil, error text) answers, once
* `mcpserver.picture(s, whole, width, height)`: A PNG of the schematic (wx): the whole drawing or the canvas's view, width x height pixels. Returns the bytes
* `mcpserver.poll()`: Look at the socket: take new connections, read them and serve the requests that are complete (the timer calls it). Not again while a request is served: a dialog the request opens (asking whether to trust a library's code, say) runs the event loop, whose timer would serve the same request again, and again, a dialog each time. The other requests wait until it is served
* `mcpserver.running()`: Whether the server is running
* `mcpserver.start(port)`: Start the server on 127.0.0.1 at port (default the setting, 8765). true, or nil and why (a port in use)
* `mcpserver.stop()`: Stop the server: its connections are closed and the requests waiting are dropped
* `mcpserver.turn(inst, how)`: Turn an instance as the editor does (the wires follow, its texts stay readable)
* `mcpserver.url()`: The server's address: http://127.0.0.1:<port>/mcp
