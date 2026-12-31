export type Imported = import("./mod").Held;
export type ModuleOnly = import("./mod");
export type Generic = import("./mod").Box<string>;
