//! KConfig parser and data models for Busybox configuration.
//!
//! This module parses Busybox Kconfig definitions (from `Config.in`, `Config.src`,
//! and inline `//config:` C comments) into a structured schema (`KConfig`) stored in
//! `src/BBConfig.zon`.
//!
//! Key capabilities:
//! - Canonical topological sorting: options are ordered such that all prerequisite
//!   dependencies appear before dependants.
//! - Default-empty initialization: `KConfig` has default values on all fields, allowing
//!   `src/BBConfig.zon` to be initialized to `.{}` for easy removal and regeneration.
//! - Runtime configuration headers: avoids compile-time branch quota exhaustion from
//!   `ConfigHeader` by using `make_autoconf_h` at runtime.
//! - Source file tracking: records C and assembly files along with their enabling conditions.

const std = @import("std");
const KConfig = @This();

pub const Index = u32;

/// All KConfig configuration options, canonically sorted with dependencies before dependants.
options: []const Option = &.{},

/// All menu sections declared via `menu` ... `endmenu`.
menus: []const Menu = &.{},

/// All comment entries declared via `comment "..."`.
comments: []const Comment = &.{},

/// All source files and their enabling condition symbols extracted from `Kbuild.src` and `//kbuild:` comments.
cfiles: []const CFile = &.{},

/// A configuration option entry (`config <NAME>`).
pub const Option = struct {
    name: []const u8 = "",
    type: OptType = .UNKNOWN,
    prompt: ?[]const u8 = null,
    default: ?OptValue = null,
    menu: ?Index = null,
    depdendencies: []const Dependency = &.{},
    selects: []const []const u8 = &.{},
    range: ?Range = null,
    help: []const u8 = "",

    pub const init: Option = .{};
};

/// Type of an option's value.
pub const OptType = enum {
    UNKNOWN,
    BOOL,
    TRISTATE,
    STRING,
    HEX,
    INT,
};

/// Strongly-typed option value tagged union.
pub const OptValue = union(OptType) {
    UNKNOWN: void,
    BOOL: bool,
    TRISTATE: enum {
        yes,
        no,
        unset,
    },
    STRING: []const u8,
    HEX: []const u8,
    INT: i64,
};

/// Range constraint on an integer option (`range <min> <max>`).
pub const Range = struct {
    min: i64,
    max: i64,
};

/// A prerequisite option dependency (`depends on <option>`).
pub const Dependency = struct {
    option: []const u8,
};

/// A menu section container (`menu "<name>"`).
pub const Menu = struct {
    name: []const u8 = "",
    depdendencies: []const Dependency = &.{},

    pub const init: Menu = .{};
};

/// A comment displayed in configuration menus (`comment "<prompt>"`).
pub const Comment = struct {
    prompt: []const u8 = "",
    depdendencies: []const Dependency = &.{},
};

/// A C/Assembly source file and the conditions under which it should be compiled.
pub const CFile = struct {
    name: []const u8,
    conditions: []const []const u8 = &.{},

    /// Returns true if this source file is enabled according to the given configuration map.
    /// If `conditions` is empty or includes `"y"`, it is unconditionally enabled.
    /// Otherwise, enabled if ANY specified condition symbol evaluates to truthy/non-empty in `ch`.
    pub fn isEnabled(self: CFile, ch: Map) bool {
        if (self.conditions.len == 0) return true;
        for (self.conditions) |cond| {
            if (std.mem.eql(u8, cond, "y")) return true;
            const opt_name = if (std.mem.startsWith(u8, cond, "CONFIG_"))
                cond["CONFIG_".len..]
            else
                cond;
            if (ch.get(opt_name)) |val| {
                switch (val) {
                    .BOOL => |b| if (b) return true,
                    .INT => |i| if (i != 0) return true,
                    .STRING => |s| if (s.len > 0) return true,
                    else => {},
                }
            }
        }
        return false;
    }
};

/// Builder struct that parses Kconfig lines during `zig build update-src`.
pub const Wip = struct {
    gpa: std.mem.Allocator,
    options: std.ArrayList(Option) = .empty,
    option: Option = .init,
    help: std.ArrayList(u8) = .empty,
    menus: std.ArrayList(Menu) = .empty,
    comments: std.ArrayList(Comment) = .empty,
    cfiles: std.ArrayList(CFile) = .empty,

    menu_stack: std.ArrayList(Index) = .empty,
    menu_deps_stack: std.ArrayList(std.ArrayList([]const u8)) = .empty,
    if_stack: std.ArrayList([]const u8) = .empty,

    in_choice: bool = false,
    choice_default: ?[]const u8 = null,
    choice_depends: std.ArrayList([]const u8) = .empty,

    state: enum {
        init,
        config,
        help,
        choice,
        menu,
        comment,
        finished,
    } = .init,

    pub const FeedError = error{
        OutOfMemory,
        TypeNotKnown,
        Malformed,
        TODO,
        Finished,
    };

    /// Feeds a chunk of Kconfig text (or file content) into the parser.
    pub fn feedstr(self: *Wip, bytes: []const u8) FeedError!void {
        if (self.state == .finished) return error.Finished;
        var split = std.mem.splitAny(u8, bytes, "\r\n");

        line: while (split.next()) |line| {
            const trimmed_line = std.mem.trim(u8, line, &std.ascii.whitespace);
            if (std.mem.startsWith(u8, trimmed_line, "#")) {
                continue :line;
            }

            if (trimmed_line.len == 0) {
                if (self.state == .help) try self.help.append(self.gpa, '\n');
                continue :line;
            }

            if (self.state == .help) {
                if (line.len == 0 or line[0] == ' ' or line[0] == '\t') {
                    try self.help.appendSlice(self.gpa, trimmed_line);
                    try self.help.append(self.gpa, '\n');
                    continue :line;
                } else {
                    try self.finishBlock();
                }
            }

            const line_no_comment = if (std.mem.find(u8, trimmed_line, "#")) |pos|
                std.mem.trim(u8, trimmed_line[0..pos], &std.ascii.whitespace)
            else
                trimmed_line;

            // Handle 'comment "prompt"'
            if (std.mem.startsWith(u8, trimmed_line, "comment ")) {
                try self.finishBlock();
                const rest = std.mem.trim(u8, trimmed_line["comment ".len..], &std.ascii.whitespace);
                const title = try self.getId(rest);
                var comment_deps = std.ArrayList(Dependency).empty;
                for (self.if_stack.items) |cond| {
                    try self.extractSymbolsToDeps(cond, &comment_deps);
                }
                for (self.menu_deps_stack.items) |menu_level| {
                    for (menu_level.items) |cond| {
                        try self.extractSymbolsToDeps(cond, &comment_deps);
                    }
                }
                try self.comments.append(self.gpa, .{
                    .prompt = title,
                    .depdendencies = try comment_deps.toOwnedSlice(self.gpa),
                });
                self.state = .comment;
                continue :line;
            }

            // Handle 'menu "title"'
            if (std.mem.startsWith(u8, trimmed_line, "menu ")) {
                try self.finishBlock();
                const rest = std.mem.trim(u8, trimmed_line["menu ".len..], &std.ascii.whitespace);
                const title = try self.getId(rest);
                var menu_initial_deps = std.ArrayList(Dependency).empty;
                for (self.if_stack.items) |cond| {
                    try self.extractSymbolsToDeps(cond, &menu_initial_deps);
                }
                try self.menus.append(self.gpa, .{
                    .name = title,
                    .depdendencies = try menu_initial_deps.toOwnedSlice(self.gpa),
                });
                const menu_idx: Index = @intCast(self.menus.items.len - 1);
                try self.menu_stack.append(self.gpa, menu_idx);
                const new_level = std.ArrayList([]const u8).empty;
                try self.menu_deps_stack.append(self.gpa, new_level);
                self.state = .menu;
                continue :line;
            }

            if (std.mem.eql(u8, line_no_comment, "endmenu") or std.mem.startsWith(u8, line_no_comment, "endmenu ")) {
                try self.finishBlock();
                _ = self.menu_stack.pop();
                if (self.menu_deps_stack.pop()) |popped| {
                    var p = popped;
                    p.deinit(self.gpa);
                }
                self.state = .init;
                continue :line;
            }

            // Handle 'choice' ... 'endchoice'
            if (std.mem.eql(u8, line_no_comment, "choice") or std.mem.startsWith(u8, line_no_comment, "choice ")) {
                try self.finishBlock();
                self.in_choice = true;
                self.choice_default = null;
                self.choice_depends.clearRetainingCapacity();
                self.state = .choice;
                continue :line;
            }

            if (std.mem.eql(u8, line_no_comment, "endchoice") or std.mem.startsWith(u8, line_no_comment, "endchoice ")) {
                try self.finishBlock();
                self.in_choice = false;
                self.choice_default = null;
                self.choice_depends.clearRetainingCapacity();
                self.state = .init;
                continue :line;
            }

            // Handle 'if <condition>' ... 'endif'
            if (std.mem.startsWith(u8, trimmed_line, "if ")) {
                const cond = std.mem.trim(u8, trimmed_line["if ".len..], &std.ascii.whitespace);
                try self.if_stack.append(self.gpa, try self.gpa.dupe(u8, cond));
                continue :line;
            }

            if (std.mem.eql(u8, line_no_comment, "endif") or std.mem.startsWith(u8, line_no_comment, "endif ")) {
                if (self.if_stack.items.len > 0) {
                    _ = self.if_stack.pop();
                }
                continue :line;
            }

            // Ignored top-level directives
            if (std.mem.startsWith(u8, trimmed_line, "source ") or
                std.mem.startsWith(u8, trimmed_line, "mainmenu "))
            {
                continue :line;
            }

            // Handle 'config <NAME>'
            if (std.mem.startsWith(u8, trimmed_line, "config ")) {
                try self.finishBlock();
                self.option.name = try self.getId(trimmed_line["config ".len..]);
                if (self.menu_stack.items.len > 0) {
                    self.option.menu = self.menu_stack.getLast();
                }
                // Inherit active 'if' block conditions
                for (self.if_stack.items) |cond| {
                    try self.parseExprDependencies(cond);
                }
                // Inherit active menu conditions
                for (self.menu_deps_stack.items) |menu_level| {
                    for (menu_level.items) |cond| {
                        try self.parseExprDependencies(cond);
                    }
                }
                // Inherit choice conditions
                if (self.in_choice) {
                    for (self.choice_depends.items) |cond| {
                        try self.parseExprDependencies(cond);
                    }
                    if (self.choice_default) |def_sym| {
                        if (std.mem.eql(u8, self.option.name, def_sym)) {
                            self.option.default = .{ .BOOL = true };
                        } else {
                            self.option.default = .{ .BOOL = false };
                        }
                    }
                }
                self.state = .config;
                continue :line;
            }

            // Option type definitions
            inline for (&.{
                .{ "bool", OptType.BOOL },
                .{ "int", OptType.INT },
                .{ "string", OptType.STRING },
                .{ "tristate", OptType.TRISTATE },
                .{ "hex", OptType.HEX },
            }) |typet| {
                if ((self.state == .config or self.state == .choice) and std.mem.startsWith(u8, trimmed_line, typet[0])) {
                    if (trimmed_line.len == typet[0].len or trimmed_line[typet[0].len] == ' ' or trimmed_line[typet[0].len] == '\t' or trimmed_line[typet[0].len] == '#') {
                        const rest = trimmed_line[typet[0].len..];
                        self.option.type = typet[1];
                        const rest_clean = std.mem.trim(u8, if (std.mem.find(u8, rest, "#")) |pos| rest[0..pos] else rest, &std.ascii.whitespace);
                        if (rest_clean.len > 0) {
                            self.option.prompt = try self.getId(rest_clean);
                        }
                        continue :line;
                    }
                }
            }

            // Handle 'prompt "..."' inside choice or config
            if (std.mem.startsWith(u8, trimmed_line, "prompt ")) {
                const rest = std.mem.trim(u8, trimmed_line["prompt ".len..], &std.ascii.whitespace);
                if (self.state == .config) {
                    self.option.prompt = try self.getId(rest);
                }
                continue :line;
            }

            // Handle 'default <VAL>'
            if (std.mem.startsWith(u8, trimmed_line, "default ")) {
                const rest = trimmed_line["default ".len..];
                const rest_no_comment = std.mem.trim(u8, if (std.mem.find(u8, rest, "#")) |endpos|
                    rest[0..endpos]
                else
                    rest, &std.ascii.whitespace);

                if (self.in_choice and (self.state == .choice or self.state == .init)) {
                    self.choice_default = try self.getId(rest_no_comment);
                    continue :line;
                }

                switch (self.option.type) {
                    .UNKNOWN => return error.TypeNotKnown,
                    .BOOL => {
                        if (std.mem.eql(u8, rest_no_comment, "y")) {
                            self.option.default = .{ .BOOL = true };
                            continue :line;
                        }
                        if (std.mem.eql(u8, rest_no_comment, "n")) {
                            self.option.default = .{ .BOOL = false };
                            continue :line;
                        }
                        if (self.choice_default) |def_sym| {
                            self.option.default = .{ .BOOL = std.mem.eql(u8, self.option.name, def_sym) };
                        } else {
                            self.option.default = .{ .BOOL = false };
                        }
                    },
                    .INT => {
                        const intval = if (std.mem.startsWith(u8, rest_no_comment, "0x") or std.mem.startsWith(u8, rest_no_comment, "0X"))
                            std.fmt.parseInt(i64, rest_no_comment[2..], 16) catch 0
                        else
                            std.fmt.parseInt(i64, rest_no_comment, 10) catch 0;

                        self.option.default = .{ .INT = intval };
                    },
                    .STRING => {
                        const strval = try self.getId(rest_no_comment);
                        self.option.default = .{ .STRING = strval };
                    },
                    .HEX => {
                        const hexval = try self.getId(rest_no_comment);
                        self.option.default = .{ .HEX = hexval };
                    },
                    else => {},
                }
                continue :line;
            }

            // Handle 'depends on <EXPR>'
            if (std.mem.startsWith(u8, trimmed_line, "depends on ")) {
                const expr = std.mem.trim(u8, trimmed_line["depends on ".len..], &std.ascii.whitespace);
                if (self.state == .config) {
                    try self.parseExprDependencies(expr);
                } else if (self.in_choice or self.state == .choice) {
                    try self.choice_depends.append(self.gpa, try self.gpa.dupe(u8, expr));
                } else if (self.state == .comment) {
                    if (self.comments.items.len > 0) {
                        var deps = std.ArrayList(Dependency).empty;
                        defer deps.deinit(self.gpa);
                        try deps.appendSlice(self.gpa, self.comments.items[self.comments.items.len - 1].depdendencies);
                        try self.extractSymbolsToDeps(expr, &deps);
                        self.comments.items[self.comments.items.len - 1].depdendencies = try deps.toOwnedSlice(self.gpa);
                    }
                } else if (self.state == .menu) {
                    if (self.menus.items.len > 0) {
                        var deps = std.ArrayList(Dependency).empty;
                        defer deps.deinit(self.gpa);
                        try deps.appendSlice(self.gpa, self.menus.items[self.menus.items.len - 1].depdendencies);
                        try self.extractSymbolsToDeps(expr, &deps);
                        self.menus.items[self.menus.items.len - 1].depdendencies = try deps.toOwnedSlice(self.gpa);
                    }
                    if (self.menu_deps_stack.items.len > 0) {
                        try self.menu_deps_stack.items[self.menu_deps_stack.items.len - 1].append(self.gpa, try self.gpa.dupe(u8, expr));
                    }
                } else {
                    if (self.menu_deps_stack.items.len > 0) {
                        try self.menu_deps_stack.items[self.menu_deps_stack.items.len - 1].append(self.gpa, try self.gpa.dupe(u8, expr));
                        if (self.menus.items.len > 0) {
                            var deps = std.ArrayList(Dependency).empty;
                            defer deps.deinit(self.gpa);
                            try deps.appendSlice(self.gpa, self.menus.items[self.menus.items.len - 1].depdendencies);
                            try self.extractSymbolsToDeps(expr, &deps);
                            self.menus.items[self.menus.items.len - 1].depdendencies = try deps.toOwnedSlice(self.gpa);
                        }
                    }
                }
                continue :line;
            }

            // Handle 'select <SYM>'
            if (std.mem.startsWith(u8, trimmed_line, "select ")) {
                const rest = std.mem.trim(u8, trimmed_line["select ".len..], &std.ascii.whitespace);
                const sym = if (std.mem.find(u8, rest, " ")) |sp| rest[0..sp] else rest;
                try self.addSelect(sym);
                continue :line;
            }

            // Handle 'range <min> <max>'
            if (std.mem.startsWith(u8, trimmed_line, "range ")) {
                const rest = std.mem.trim(u8, trimmed_line["range ".len..], &std.ascii.whitespace);
                var tokens = std.mem.tokenizeAny(u8, rest, &std.ascii.whitespace);
                if (tokens.next()) |min_s| {
                    if (tokens.next()) |max_s| {
                        const min_v = std.fmt.parseInt(i64, min_s, 10) catch 0;
                        const max_v = std.fmt.parseInt(i64, max_s, 10) catch 0;
                        self.option.range = .{ .min = min_v, .max = max_v };
                    }
                }
                continue :line;
            }

            // Handle 'help'
            if (std.mem.startsWith(u8, line, "\thelp") or std.mem.eql(u8, trimmed_line, "help")) {
                self.state = .help;
                continue :line;
            }

            if (self.state == .choice) {
                continue :line;
            }

            if (self.state == .comment or self.state == .menu) {
                self.state = .init;
            }

            std.log.err("state: {} unknown line:\"{f}\"", .{ self.state, std.zig.fmtString(line) });
            return error.TODO;
        }
    }

    /// Completes parsing, performs canonical topological sort, and marks finished.
    pub fn finish(self: *Wip) !void {
        try self.finishBlock();
        const sorted = try topologicalSort(self.gpa, self.options.items);
        self.options.items = sorted;
        self.state = .finished;
    }

    /// Converts the WIP state into the final immutable `KConfig` instance.
    pub fn config(self: Wip) KConfig {
        return .{
            .options = self.options.items,
            .menus = self.menus.items,
            .comments = self.comments.items,
            .cfiles = self.cfiles.items,
        };
    }

    fn getId(self: Wip, bytes: []const u8) ![]u8 {
        const trimmed = std.mem.trim(u8, bytes, &std.ascii.whitespace);
        var slice = trimmed;

        if (slice.len >= 2) {
            if ((slice[0] == '"' and slice[slice.len - 1] == '"') or
                (slice[0] == '\'' and slice[slice.len - 1] == '\''))
            {
                slice = slice[1 .. slice.len - 1];
            } else if (std.mem.find(u8, slice, "\"")) |startpos| {
                if (std.mem.find(u8, slice[startpos + 1 ..], "\"")) |endpos| {
                    slice = slice[startpos + 1 .. startpos + 1 + endpos];
                }
            } else if (std.mem.find(u8, slice, "'")) |startpos| {
                if (std.mem.find(u8, slice[startpos + 1 ..], "'")) |endpos| {
                    slice = slice[startpos + 1 .. startpos + 1 + endpos];
                }
            }
        }

        if (std.mem.find(u8, slice, "#")) |hash_pos| {
            slice = std.mem.trim(u8, slice[0..hash_pos], &std.ascii.whitespace);
        }

        var unescaped = std.ArrayList(u8).empty;
        errdefer unescaped.deinit(self.gpa);
        var i: usize = 0;
        while (i < slice.len) {
            if (slice[i] == '\\' and i + 1 < slice.len) {
                switch (slice[i + 1]) {
                    'n' => try unescaped.append(self.gpa, '\n'),
                    't' => try unescaped.append(self.gpa, '\t'),
                    'r' => try unescaped.append(self.gpa, '\r'),
                    '\\', '"', '\'' => try unescaped.append(self.gpa, slice[i + 1]),
                    else => {
                        try unescaped.append(self.gpa, slice[i]);
                        try unescaped.append(self.gpa, slice[i + 1]);
                    },
                }
                i += 2;
            } else {
                try unescaped.append(self.gpa, slice[i]);
                i += 1;
            }
        }
        return try unescaped.toOwnedSlice(self.gpa);
    }

    fn addOptionDependency(self: *Wip, opt_name: []const u8) !void {
        if (opt_name.len == 0) return;
        if (std.mem.eql(u8, opt_name, "y") or std.mem.eql(u8, opt_name, "n") or std.mem.eql(u8, opt_name, "m")) return;

        const clean_name = if (std.mem.startsWith(u8, opt_name, "CONFIG_"))
            opt_name["CONFIG_".len..]
        else
            opt_name;

        for (self.option.depdendencies) |dep| {
            if (std.mem.eql(u8, dep.option, clean_name)) return;
        }

        var list = std.ArrayList(Dependency).empty;
        defer list.deinit(self.gpa);
        try list.appendSlice(self.gpa, self.option.depdendencies);
        try list.append(self.gpa, .{ .option = try self.gpa.dupe(u8, clean_name) });
        self.option.depdendencies = try list.toOwnedSlice(self.gpa);
    }

    fn parseExprDependencies(self: *Wip, expr: []const u8) !void {
        var i: usize = 0;
        while (i < expr.len) {
            while (i < expr.len and !std.ascii.isAlphanumeric(expr[i]) and expr[i] != '_') : (i += 1) {}
            if (i >= expr.len) break;
            const start = i;
            while (i < expr.len and (std.ascii.isAlphanumeric(expr[i]) or expr[i] == '_')) : (i += 1) {}
            const token = expr[start..i];
            if (!std.ascii.isDigit(token[0])) {
                try self.addOptionDependency(token);
            }
        }
    }

    fn extractSymbolsToDeps(self: *Wip, expr: []const u8, deps: *std.ArrayList(Dependency)) !void {
        var i: usize = 0;
        while (i < expr.len) {
            while (i < expr.len and !std.ascii.isAlphanumeric(expr[i]) and expr[i] != '_') : (i += 1) {}
            if (i >= expr.len) break;
            const start = i;
            while (i < expr.len and (std.ascii.isAlphanumeric(expr[i]) or expr[i] == '_')) : (i += 1) {}
            const token = expr[start..i];
            if (!std.ascii.isDigit(token[0]) and !std.mem.eql(u8, token, "y") and !std.mem.eql(u8, token, "n")) {
                const clean = if (std.mem.startsWith(u8, token, "CONFIG_")) token["CONFIG_".len..] else token;
                var already = false;
                for (deps.items) |d| {
                    if (std.mem.eql(u8, d.option, clean)) {
                        already = true;
                        break;
                    }
                }
                if (!already) {
                    try deps.append(self.gpa, .{ .option = try self.gpa.dupe(u8, clean) });
                }
            }
        }
    }

    fn addSelect(self: *Wip, sym_name: []const u8) !void {
        if (sym_name.len == 0) return;
        const clean_name = if (std.mem.startsWith(u8, sym_name, "CONFIG_"))
            sym_name["CONFIG_".len..]
        else
            sym_name;

        for (self.option.selects) |sel| {
            if (std.mem.eql(u8, sel, clean_name)) return;
        }

        var list = std.ArrayList([]const u8).empty;
        defer list.deinit(self.gpa);
        try list.appendSlice(self.gpa, self.option.selects);
        try list.append(self.gpa, try self.gpa.dupe(u8, clean_name));
        self.option.selects = try list.toOwnedSlice(self.gpa);
    }

    fn finishBlock(self: *Wip) FeedError!void {
        if (self.state == .help) {
            if (self.option.name.len > 0) {
                self.option.help = try self.help.toOwnedSlice(self.gpa);
            }
            self.help = .empty;
        }

        if ((self.state == .config or self.state == .help) and self.option.name.len > 0) {
            if (self.option.type == .UNKNOWN) {
                std.log.err("Option '{s}' has unknown type!", .{self.option.name});
                return error.TypeNotKnown;
            }
            try self.options.append(self.gpa, self.option);
            self.option = .init;
        }
        self.state = if (self.in_choice) .choice else .init;
    }
};

/// Canonically sorts configuration options so that prerequisite dependencies appear before dependants.
/// Ties are broken deterministically by alphabetical order of option names.
/// Cycles (if any) are broken gracefully by scheduling the option with the minimum remaining prerequisites.
pub fn topologicalSort(allocator: std.mem.Allocator, options: []Option) ![]Option {
    const n = options.len;
    if (n <= 1) return options;

    var name_to_index = std.StringHashMap(usize).init(allocator);
    defer name_to_index.deinit();
    try name_to_index.ensureTotalCapacity(@intCast(n));

    for (options, 0..) |opt, i| {
        try name_to_index.put(opt.name, i);
    }

    var in_degree = try allocator.alloc(usize, n);
    defer allocator.free(in_degree);
    @memset(in_degree, 0);

    var dependants = try allocator.alloc(std.ArrayList(usize), n);
    defer {
        for (dependants) |*list| list.deinit(allocator);
        allocator.free(dependants);
    }
    for (dependants) |*list| list.* = .empty;

    for (options, 0..) |opt, i| {
        var seen_prereqs = std.AutoHashMap(usize, void).init(allocator);
        defer seen_prereqs.deinit();

        for (opt.depdendencies) |dep| {
            if (name_to_index.get(dep.option)) |p_idx| {
                if (p_idx != i and !seen_prereqs.contains(p_idx)) {
                    try seen_prereqs.put(p_idx, {});
                    try dependants[p_idx].append(allocator, i);
                    in_degree[i] += 1;
                }
            }
        }
    }

    var result = try allocator.alloc(Option, n);
    var scheduled = try allocator.alloc(bool, n);
    defer allocator.free(scheduled);
    @memset(scheduled, false);

    var scheduled_count: usize = 0;

    while (scheduled_count < n) {
        var best_idx: ?usize = null;
        for (0..n) |i| {
            if (!scheduled[i] and in_degree[i] == 0) {
                if (best_idx == null or std.mem.order(u8, options[i].name, options[best_idx.?].name) == .lt) {
                    best_idx = i;
                }
            }
        }

        if (best_idx == null) {
            var min_degree: usize = std.math.maxInt(usize);
            for (0..n) |i| {
                if (!scheduled[i]) {
                    if (in_degree[i] < min_degree or
                        (in_degree[i] == min_degree and
                            (best_idx == null or std.mem.order(u8, options[i].name, options[best_idx.?].name) == .lt)))
                    {
                        min_degree = in_degree[i];
                        best_idx = i;
                    }
                }
            }
        }

        const chosen = best_idx orelse break;
        scheduled[chosen] = true;
        result[scheduled_count] = options[chosen];
        scheduled_count += 1;

        for (dependants[chosen].items) |dep_idx| {
            if (in_degree[dep_idx] > 0) {
                in_degree[dep_idx] -= 1;
            }
        }
    }

    return result;
}

pub const Map = std.array_hash_map.String(OptValue);

pub const JsonMap = std.json.ArrayHashMap(OptValue);

pub fn mapFormatJson(map: Map) JsonMap {
    return .{
        .map = map,
    };
}

/// Populates an active configuration map using `std.Build` options with fallbacks to defaults.
pub fn addMap(self: @This(), b: *std.Build) Map {
    var map: Map = Map.init(b.allocator, &.{}, &.{}) catch @panic("OOM");
    for (self.options) |option| {
        switch (option.type) {
            .BOOL => {
                const option_name = option.name;
                const value = if (option.default) |default|
                    b.option(bool, option.name, option.help) orelse default.BOOL
                else
                    b.option(bool, option.name, option.help) orelse false;
                map.put(b.allocator, option_name, .{ .BOOL = value }) catch @panic("OOM");
            },
            .STRING => {
                const option_name = option.name;
                const default = if (option.default) |default| default.STRING else "";
                const value = b.option([]const u8, option.name, option.help) orelse default;
                map.put(b.allocator, option_name, .{ .STRING = value }) catch @panic("OOM");
            },
            .INT => {
                const option_name = option.name;
                const default = if (option.default) |default| default.INT else 0;
                const value = b.option(i64, option.name, option.help) orelse default;
                map.put(b.allocator, option_name, .{ .INT = value }) catch @panic("OOM");
            },
            else => continue,
        }
    }
    return map;
}

/// Loads configuration overrides from a JSON file path and merges them with default options.
pub fn fromJsonFile(self: @This(), b: *std.Build, path: []const u8) Map {
    const bytes = std.Io.Dir.cwd().readFileAllocOptions(
        b.graph.io,
        path,
        b.allocator,
        .unlimited,
        .@"1",
        null,
    ) catch @panic("Failed to read JSON config file");
    const config = std.json.parseFromSliceLeaky(
        JsonMap,
        b.allocator,
        bytes,
        .{
            .ignore_unknown_fields = true,
        },
    ) catch @panic("Failed to parse JSON config file");

    var map: Map = Map.init(b.allocator, &.{}, &.{}) catch @panic("OOM");
    for (self.options) |option| {
        const default_value: OptValue = if (option.default) |default| default else switch (option.type) {
            .BOOL => .{ .BOOL = false },
            .STRING => .{ .STRING = "" },
            .INT => .{ .INT = 0 },
            else => continue,
        };
        map.put(b.allocator, option.name, default_value) catch @panic("OOM");
    }
    var iter = config.map.iterator();
    while (iter.next()) |entry| {
        const gop = map.getOrPut(b.allocator, entry.key_ptr.*) catch @panic("OOM");
        if (!gop.found_existing) {
            std.log.err("option not found: {s}", .{entry.key_ptr.*});
            @panic("UnknownOption");
        }
        gop.value_ptr.* = entry.value_ptr.*;
    }
    return map;
}

test "KConfig default empty initialization" {
    const empty: KConfig = .{};
    try std.testing.expectEqual(@as(usize, 0), empty.options.len);
    try std.testing.expectEqual(@as(usize, 0), empty.menus.len);
    try std.testing.expectEqual(@as(usize, 0), empty.comments.len);
    try std.testing.expectEqual(@as(usize, 0), empty.cfiles.len);
}

test "topologicalSort orders dependencies before dependants" {
    const allocator = std.testing.allocator;
    var opts = [_]Option{
        .{
            .name = "B_DEPENDANT",
            .type = .BOOL,
            .depdendencies = &.{.{ .option = "A_DEPENDENCY" }},
        },
        .{
            .name = "A_DEPENDENCY",
            .type = .BOOL,
        },
        .{
            .name = "C_INDEPENDENT",
            .type = .BOOL,
        },
    };

    const sorted = try topologicalSort(allocator, &opts);
    defer allocator.free(sorted);

    // Prerequisite A must appear before B
    var a_idx: ?usize = null;
    var b_idx: ?usize = null;
    for (sorted, 0..) |opt, i| {
        if (std.mem.eql(u8, opt.name, "A_DEPENDENCY")) a_idx = i;
        if (std.mem.eql(u8, opt.name, "B_DEPENDANT")) b_idx = i;
    }

    try std.testing.expect(a_idx != null);
    try std.testing.expect(b_idx != null);
    try std.testing.expect(a_idx.? < b_idx.?);
}

test "CFile isEnabled evaluation" {
    const allocator = std.testing.allocator;
    var map = Map.init(allocator, &.{}, &.{}) catch unreachable;
    defer map.deinit(allocator);

    try map.put(allocator, "ECHO", .{ .BOOL = true });
    try map.put(allocator, "FALSE", .{ .BOOL = false });

    const cfile1 = CFile{ .name = "coreutils/echo.c", .conditions = &.{"ECHO"} };
    const cfile2 = CFile{ .name = "coreutils/false.c", .conditions = &.{"FALSE"} };
    const cfile_uncond = CFile{ .name = "libbb/common.c", .conditions = &.{} };

    try std.testing.expect(cfile1.isEnabled(map));
    try std.testing.expect(!cfile2.isEnabled(map));
    try std.testing.expect(cfile_uncond.isEnabled(map));
}
