# instances

The Instances page: one line per part of the open schematic (reference, component, properties). Also a small
example of a plugin. Comes with rigeda.

## Use it

* The **Instances** tab of the side panel (View > Panels > Side panel) lists the parts and follows the
  schematic's changes.
* Tools > Instances > List the instances prints the same lines in the log.
* Right click a part > Instances > Describe puts its line in the log.

## An example of a plugin

Its `init.lua` (about 60 lines) shows the plugin interface:

* it extends a core class (`Instance:describe()`);
* it adds a menu item, a right click menu item and a side page;
* it listens to core events.

To write a plugin, start with the [tutorials](https://rigeda.org/docs/Tutorials.html) and
[Writing plugins](https://rigeda.org/docs/Writing_plugins.html).

<!-- API -->

## API

Made from the comments in the source (the same text `help("instances")` shows in the Lua terminal) by rigeda's `tools/pluginreadme.lua`.

```lua
local instances = rigeda.plugins.get("instances")
```

