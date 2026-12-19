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

Every function: [the plugins' API](https://rigeda.org/docs/API_plugins.html). More:
[Connecting an AI](https://rigeda.org/docs/Connecting_an_AI.html).
