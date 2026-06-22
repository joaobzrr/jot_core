List_Item_Spacing :: enum {
    INVALID;
    PRESERVE;
    TIGHT;
    LOOSE;
}

Format_Options :: struct {
    list_item_spacing := List_Item_Spacing.PRESERVE;
    default_unordered_marker: u8 = #char "-";
}

Workspace :: struct {
    paths:      [..]string;
    path_to_id: Table(string, File_ID);
    documents:  Table(File_ID, *Document);
    index:      Workspace_Index;
    vault_root: string;
    format_options: Format_Options;
}

Block_Line :: struct {
    block_id:          string;
    line_text:         string;
    file_id:           File_ID;
    file_path:         string;
    sort_key:          string;  // ASCII-folded, for binary search
    has_persistent_id: bool;
    insertion_row:     s32;
    insertion_col:     s32;
}

Workspace_Index :: struct {
    blocks_by_id:   Table(string, *Block);
    refs_by_target: Table(string, [..]*Reference);
}

Document :: struct {
    #as using buffer: Buffer;

    file_id:     File_ID;
    hash:        u32;
    doc_node:    *Jaidown.Node;
    blocks:      []Block;
    refs:        []Reference;
    diagnostics: []Diagnostic;
    pool:        Pool;
}

Block :: struct {
    id:                string;
    has_persistent_id: bool;
    parent_id:         string;
    file_id:           File_ID;

    range:    Range;
    id_range: Range;

    content_start_line: s32;
    content_end_line:   s32;
}

Reference_Kind :: enum {
    FILE;
    BLOCK;
}

Reference :: struct {
    kind:     Reference_Kind;
    file_id:  File_ID;
    range:    Range;
    target:   string;
    resolved: bool;
}

Referent :: struct {
    kind:    Reference_Kind;
    file_id: File_ID;
    block:  *Block;
}

File_ID :: #type,distinct u32;

Position :: struct {
    row: s32;
    col: s32;
}

Range :: struct {
    start: Position;
    end:   Position;
}

Location :: struct {
    file_id: File_ID;
    range:   Range;
}

Text_Edit :: struct {
    range:    Range;
    new_text: string;
}

Workspace_Edit :: struct {
    file_id:  File_ID;
    range:    Range;
    new_text: string;
}

Diagnostic_Severity :: enum {
    ERROR   :: 1;
    WARNING :: 2;
    INFO    :: 3;
    HINT    :: 4;
}

Diagnostic :: struct {
    range:    Range;
    severity: Diagnostic_Severity;
    code:     string;
    message:  string;
}

Code_Lens :: struct {
    range:           Range;
    is_file:         bool;
    reference_count: int;
}

Highlight_Kind :: enum {
    WIKILINK;
    BLOCK_REF;
    BLOCK_ID;
}

Highlight_Token :: struct {
    range:    Range;
    kind:     Highlight_Kind;
    resolved: bool;
}

Completion_Kind :: enum {
    NONE     :: 0;
    WIKILINK :: 1;
    BLOCK    :: 2;
    MDLINK   :: 3;
}

Completion_Target :: struct {
    kind:       Completion_Kind;
    text:       string;
    range:      Range;
    has_closer: bool;
}

Completion_Item :: struct {
    label:       string;
    replacement: string;
    kind:        Completion_Kind;
}

// -------------------------------------------------------------------
// Text model -- line offsets and position math
// -------------------------------------------------------------------

Buffer :: struct {
    text:         string;
    line_offsets: []s64;
}

make_buffer :: (text: string) -> Buffer {
    buffer: Buffer;
    buffer.text = copy_string(text);

    offsets: [..]s64;
    array_add(*offsets, 0);
    for text if it == #char "\n" array_add(*offsets, it_index + 1);
    buffer.line_offsets = offsets;

    return buffer;
}

position_to_offset :: (buffer: Buffer, pos: Position) -> s64 {
    if pos.row < 0 || pos.row >= buffer.line_offsets.count return -1;
    offset := buffer.line_offsets[pos.row] + pos.col;
    max_offset := ifx pos.row+1 < buffer.line_offsets.count then buffer.line_offsets[pos.row+1] else buffer.text.count;
    if offset > max_offset return max_offset;
    return offset;
}

offset_to_position :: (buffer: Buffer, offset: s64) -> Position {
    if offset < 0 return .{0, 0};
    if offset >= buffer.text.count return .{cast(s32, buffer.line_offsets.count-1), 0};

    row: s32;
    for 1..buffer.line_offsets.count-1 {
        if offset < buffer.line_offsets[it] break;
        row = xx it;
    }

    col := offset - buffer.line_offsets[row];
    return .{row, xx col};
}

get_line :: (buffer: Buffer, row: s32) -> string {
    if row < 0 || row >= buffer.line_offsets.count return "";

    start := buffer.line_offsets[row];
    end: s64;
    if row+1 < buffer.line_offsets.count {
        end = buffer.line_offsets[row+1];
    } else {
        end = buffer.text.count;
    }

    return slice(buffer.text, start, end - start);
}

range_contains_position :: (range: Range, pos: Position) -> bool {
    if pos.row < range.start.row || pos.row > range.end.row return false;
    if pos.row == range.start.row && pos.col < range.start.col return false;
    if pos.row == range.end.row   && pos.col >= range.end.col  return false;
    return true;
}

// -------------------------------------------------------------------
// Document-level queries -- lookup inside a single document
// -------------------------------------------------------------------

get_reference_at :: (doc: *Document, pos: Position) -> (ref: Reference, found: bool) {
    for doc.refs {
        if range_contains_position(it.range, pos) {
            return it, true;
        }
    }
    return .{}, false;
}

get_referent_at :: (doc: *Document, pos: Position) -> (Referent, bool) {
    for * block: doc.blocks {
        if range_contains_position(block.id_range, pos) {
            r: Referent;
            r.kind = .BLOCK;
            r.file_id = block.file_id;
            r.block = block;
            return r, true;
        }
    }
    return .{}, false;
}

// -------------------------------------------------------------------
// Workspace-level queries -- cross-document resolution and counting
// -------------------------------------------------------------------

resolve_reference :: (workspace: *Workspace, ref: Reference) -> (Referent, bool) {
    if ref.kind == .BLOCK {
        block, ok := table_find(*workspace.index.blocks_by_id, ref.target);
        if ok {
            r: Referent;
            r.kind = .BLOCK;
            r.file_id = block.file_id;
            r.block = block;
            return r, true;
        }
    } else {
        file_id := get_file_id_by_name(workspace, ref.target);
        if file_id != 0 {
            r: Referent;
            r.kind = .FILE;
            r.file_id = file_id;
            return r, true;
        }
    }
    return .{}, false;
}

resolve_referent_at :: (workspace: *Workspace, doc: *Document, pos: Position) -> (Referent, bool) {
    ref, found_ref := get_reference_at(doc, pos);
    if found_ref {
        r, ok := resolve_reference(workspace, ref);
        return r, ok;
    }

    r, found := get_referent_at(doc, pos);
    if found return r, true;

    r.kind = .FILE;
    r.file_id = doc.file_id;
    return r, true;
}

count_references :: (workspace: *Workspace, referent: Referent) -> int {
    target := get_referent_target(workspace, referent);
    refs, found := table_find(*workspace.index.refs_by_target, target);
    return ifx found then refs.count else 0;
}

get_document_by_path :: (workspace: *Workspace, path: string) -> *Document {
    file_id, found := table_find(*workspace.path_to_id, path);
    if !found return null;
    doc, found_doc := table_find(*workspace.documents, file_id);
    if !found_doc return null;
    return doc;
}

get_document_diagnostics :: (workspace: *Workspace, path: string) -> []Diagnostic {
    doc := get_document_by_path(workspace, path);
    if !doc return .[];
    return doc.diagnostics;
}

get_hover_content :: (workspace: *Workspace, path: string, pos: Position) -> (string, bool) {
    doc := get_document_by_path(workspace, path);
    if !doc return "", false;

    referent, ok := resolve_referent_at(workspace, doc, pos);
    if !ok return "", false;

    target_doc, found_target := table_find(*workspace.documents, referent.file_id);
    if !found_target return "", false;

    if referent.kind == .FILE {
        return target_doc.buffer.text, true;
    }

    // BLOCK: extract lines from the block's range
    builder: String_Builder;
    for referent.block.range.start.row .. referent.block.range.end.row {
        line := get_line(target_doc.buffer, it);
        if ends_with(line, "\n") then line.count -= 1;
        if it > referent.block.range.start.row  append(*builder, "\n");
        append(*builder, line);
    }
    return builder_to_string(*builder,, temp), true;
}

get_definition :: (workspace: *Workspace, path: string, pos: Position) -> (Location, bool) {
    doc := get_document_by_path(workspace, path);
    if !doc return .{}, false;

    referent, ok := resolve_referent_at(workspace, doc, pos);
    if !ok return .{}, false;

    loc: Location;
    loc.file_id = referent.file_id;
    if referent.kind == .BLOCK {
        loc.range = referent.block.range;
    }
    return loc, true;
}

get_references_to :: (workspace: *Workspace, path: string, pos: Position) -> []Location {
    doc := get_document_by_path(workspace, path);
    if !doc return .[];

    referent, ok := resolve_referent_at(workspace, doc, pos);
    if !ok return .[];

    target := get_referent_target(workspace, referent);
    refs, found_refs := table_find(*workspace.index.refs_by_target, target);
    if !found_refs return .[];

    result: [..]Location;
    result.allocator = temp;
    for ref: refs {
        loc: Location;
        loc.file_id = ref.file_id;
        loc.range = ref.range;
        array_add(*result, loc);
    }
    return result;
}

File_Creation_Candidate :: struct {
    target:        string;
    relative_path: string;
    absolute_path: string;
    range:         Range;
}

get_file_creation_candidate :: (workspace: *Workspace, path: string, pos: Position) -> (File_Creation_Candidate, bool) {
    doc := get_document_by_path(workspace, path);
    if !doc return .{}, false;

    ref, found_ref := get_reference_at(doc, pos);
    if !found_ref return .{}, false;
    if ref.kind != .FILE return .{}, false;
    if ref.resolved return .{}, false;

    // Reject path traversal and absolute paths
    if contains(ref.target, "..") return .{}, false;
    if ref.target.count > 0 && (ref.target[0] == #char "/" || ref.target[0] == #char "\\") return .{}, false;
    if contains(ref.target, ":") return .{}, false;

    relative := name_to_path(ref.target);
    absolute := tprint("%/%", workspace.vault_root, relative);

    result: File_Creation_Candidate;
    result.target        = ref.target;
    result.relative_path = relative;
    result.absolute_path = absolute;
    result.range         = ref.range;
    return result, true;
}

Rename_Changeset :: struct {
    edits:        []Workspace_Edit;
    file_renames: []File_Rename;
}

File_Rename :: struct {
    src_file_id: File_ID;
    dst_name:    string;
}

get_rename_changes :: (workspace: *Workspace, path: string, pos: Position, new_name: string) -> Rename_Changeset {
    result: Rename_Changeset;

    doc := get_document_by_path(workspace, path);
    if !doc return result;

    referent, ok := resolve_referent_at(workspace, doc, pos);
    if !ok return result;

    target := get_referent_target(workspace, referent);

    edits: [..]Workspace_Edit;
    edits.allocator = temp;

    if referent.kind == .BLOCK && referent.block.has_persistent_id {
        // Edit the block ID itself (id_range already excludes '^')
        edit: Workspace_Edit;
        edit.file_id = referent.file_id;
        edit.range = referent.block.id_range;
        edit.new_text = new_name;
        array_add(*edits, edit);
    }

    refs, found_refs := table_find(*workspace.index.refs_by_target, target);
    if found_refs {
        for ref: refs {
            edit: Workspace_Edit;
            edit.file_id = ref.file_id;
            edit.range = ref.range;
            if referent.kind == .BLOCK {
                edit.new_text = tprint("((%))", new_name);
            } else {
                edit.new_text = tprint("[[%]]", new_name);
            }
            array_add(*edits, edit);
        }
    }

    result.edits = edits;

    // File rename: only for file referents, and only if target is resolved
    if referent.kind == .FILE {
        dst_path := name_to_path(new_name);
        // Pre-flight: refuse if destination already exists
        existing_id, exists := table_find(*workspace.path_to_id, dst_path);
        if !exists {
            renames: [..]File_Rename;
            renames.allocator = temp;
            rename: File_Rename;
            rename.src_file_id = referent.file_id;
            rename.dst_name = new_name;
            array_add(*renames, rename);
            result.file_renames = renames;
        }
    }

    return result;
}

get_code_lenses :: (workspace: *Workspace, path: string) -> []Code_Lens {
    doc := get_document_by_path(workspace, path);
    if !doc return .[];

    referents: [..]Referent;
    referents.allocator = temp;

    array_add(*referents, Referent.{kind = .FILE, file_id = doc.file_id});
    for * block: doc.blocks {
        referent := Referent.{kind = .BLOCK, file_id = doc.file_id, block = block};
        array_add(*referents, referent);
    }

    lenses: [..]Code_Lens;
    lenses.allocator = temp;
    for referent: referents {
        count := count_references(workspace, referent);
        if !count continue;

        lens: Code_Lens;
        lens.reference_count = count;

        if referent.kind == {
        case .FILE;
            lens.is_file = true;
        case .BLOCK;
            lens.range = referent.block.range;
        }

        array_add(*lenses, lens);
    }

    return lenses;
}

get_highlights :: (workspace: *Workspace, path: string) -> []Highlight_Token {
    doc := get_document_by_path(workspace, path);
    if !doc return .[];

    tokens: [..]Highlight_Token;
    tokens.allocator = temp;

    for block: doc.blocks {
        if block.id_range.start.row < 0 continue;
        token: Highlight_Token;
        token.range = block.id_range;
        token.kind = .BLOCK_ID;
        token.resolved = true;
        array_add(*tokens, token);
    }

    for ref: doc.refs {
        token: Highlight_Token;
        token.range = ref.range;
        token.resolved = ref.resolved;
        if ref.kind == {
        case .FILE;
            token.kind = .WIKILINK;
        case .BLOCK;
            token.kind = .BLOCK_REF;
        }
        array_add(*tokens, token);
    }

    return tokens;
}

get_referent_target :: (workspace: *Workspace, referent: Referent) -> string {
    if referent.kind == .BLOCK return referent.block.id;
    return path_to_name(get_path(workspace, referent.file_id));
}

// -------------------------------------------------------------------
// Completion queries
// -------------------------------------------------------------------

get_link_targets :: (workspace: *Workspace) -> []Completion_Item {
    items: [..]Completion_Item;
    items.allocator = temp;

    for id, path: workspace.path_to_id {
        item: Completion_Item;
        item.label = path_to_name(path);
        item.replacement = item.label;
        item.kind = .WIKILINK;
        array_add(*items, item);
    }

    return items;
}

get_block_candidates :: (workspace: *Workspace, path: string, query: string, max_results: int) -> ([]Block_Line, int) {
    doc := get_document_by_path(workspace, path);
    if !doc return .[], 0;

    file_id := doc.file_id;
    folded_query := ascii_fold(query);

    // Build block line list on-demand
    lines: [..]Block_Line;
    lines.allocator = temp;

    for d: workspace.documents {
        doc_path := get_path(workspace, d.file_id);
        for * block: d.blocks {
            // Find first non-empty line in block content, strip list markers
            first_line := "";
            for row: block.content_start_line..block.content_end_line {
                line := get_line(d.buffer, row);
                trimmed := trim(line);
                if trimmed.count > 0 {
                    // Strip leading list markers (-, *, #, etc.)
                    first_line = trimmed;
                    if first_line.count >= 2 && (first_line[0] == #char "-" || first_line[0] == #char "*") && first_line[1] == #char " " {
                        first_line = trim(slice(first_line, 2, first_line.count - 2));
                    } else if first_line.count >= 3 && first_line[0] == #char "#" {
                        // Skip heading markers
                        start := 0;
                        while start < first_line.count && first_line[start] == #char "#"  start += 1;
                        if start < first_line.count && first_line[start] == #char " "  start += 1;
                        first_line = trim(slice(first_line, start, first_line.count - start));
                    }
                    break;
                }
            }
            if first_line.count == 0 continue;

            // Ensure every block has a persistent ID for referencing.
            persistent_id := block.id;
            if !block.has_persistent_id {
                persistent_id = generate_persistent_block_id(workspace);
            }

            bl: Block_Line;
            bl.block_id          = persistent_id;
            bl.line_text         = first_line;
            bl.file_id           = d.file_id;
            bl.file_path         = doc_path;
            bl.sort_key          = ascii_fold(first_line);
            bl.has_persistent_id = block.has_persistent_id;
            bl.insertion_row     = block.content_end_line;
            bl.insertion_col     = cast(s32, get_line(d.buffer, block.content_end_line).count);
            array_add(*lines, bl);
        }
    }

    if lines.count == 0 return .[], 0;

    // Sort by ASCII-folded content for prefix binary search
    quick_sort(lines, (a: Block_Line, b: Block_Line) -> int {
        return compare_strings(a.sort_key, b.sort_key);
    });

    // Find the start of the prefix range
    start := lines.count;
    for i: 0..lines.count - 1 {
        if starts_with(lines[i].sort_key, folded_query) {
            start = i;
            break;
        }
        if compare_strings(lines[i].sort_key, folded_query) > 0 {
            return .[], 0;
        }
    }
    if start >= lines.count return .[], 0;

    // Collect matching candidates
    results: [..]Block_Line;
    results.allocator = temp;
    total_matching := 0;

    for i: start..lines.count - 1 {
        line := lines[i];
        if !starts_with(line.sort_key, folded_query) break;
        total_matching += 1;
        if max_results < 0 || results.count < max_results {
            array_add(*results, line);
        }
    }

    return results, total_matching;
}

// -------------------------------------------------------------------
// Completion target detection -- parse current line for [[, ((, [](
// -------------------------------------------------------------------

parse_completion_target :: (buffer: Buffer, pos: Position) -> (Completion_Target, bool) {
    line := get_line(buffer, pos.row);
    if line.count == 0 return .{}, false;

    target, ok := parse_bracket_target(line, pos, "[[", "]]", .WIKILINK);
    if ok return target, true;

    target, ok = parse_bracket_target(line, pos, "((", "))", .BLOCK);
    if ok return target, true;

    target, ok = parse_mdlink_target(line, pos);
    if ok return target, true;

    return .{}, false;
}

parse_bracket_target :: (line: string, pos: Position, opener: string, closer: string, kind: Completion_Kind) -> (target: Completion_Target, success: bool) {
    if pos.col < opener.count return .{}, false;

    // Find the rightmost opener before cursor.
    // The opener must start at or before pos.col - 1.
    opener_col := -1;
    max_start := min(pos.col - 1, cast(s32, line.count - opener.count));
    if max_start < 0 return .{}, false;
    for #v2 < 0..max_start {
        if slice(line, it, opener.count) == opener {
            opener_col = it;
            break;
        }
    }
    if opener_col == -1 return .{}, false;

    text_start := opener_col + opener.count;
    if pos.col < text_start return .{}, false;

    // Check there's no closer between opener and cursor
    has_closer := false;
    for text_start..min(pos.col + closer.count - 1, line.count - closer.count) {
        if slice(line, it, closer.count) == closer {
            if it < pos.col return .{}, false; // closer is before cursor
            has_closer = true;
            break;
        }
    }

    target: Completion_Target;
    target.text = trim(slice(line, text_start, pos.col - text_start));
    target.range.start = .{pos.row, xx text_start};
    target.range.end   = .{pos.row, xx pos.col};
    target.kind        = kind;
    target.has_closer  = has_closer;

    return target, true;
}

parse_mdlink_target :: (line: string, pos: Position) -> (target: Completion_Target, success: bool) {
    if pos.col < 2 return .{}, false;

    // Find rightmost "](" before cursor
    sep_col := -1;
    for #v2 < 0..pos.col - 1 {
        if it + 1 < line.count && line[it] == #char "]" && line[it + 1] == #char "(" {
            sep_col = it;
            break;
        }
    }
    if sep_col == -1 return .{}, false;

    // Find matching "[" by bracket counting
    open_col := -1;
    depth := 1;
    for #v2 < 0..sep_col - 1 {
        if line[it] == #char "]" {
            depth += 1;
        } else if line[it] == #char "[" {
            depth -= 1;
            if depth == 0 {
                open_col = it;
                break;
            }
        }
    }
    if open_col == -1 return .{}, false;

    url_start := sep_col + 2;
    if pos.col < url_start return .{}, false;

    // Check for closer ")" after cursor
    has_closer := false;
    for url_start..line.count - 1 {
        if line[it] == #char ")" {
            if it < pos.col return .{}, false;
            has_closer = true;
            break;
        }
    }

    target: Completion_Target;
    target.text = trim(slice(line, url_start, pos.col - url_start));
    target.range.start = .{pos.row, xx url_start};
    target.range.end   = .{pos.row, xx pos.col};
    target.kind        = .MDLINK;
    target.has_closer  = has_closer;

    return target, true;
}

path_to_name :: inline (path: string) -> string {
    assert(ends_with(path, ".md"));
    result := path;
    result.count -= 3;
    return result;
}

// -------------------------------------------------------------------
// Helpers
// -------------------------------------------------------------------

get_pool_allocator :: inline (pool: *Pool) -> Allocator {
    return .{pool_allocator_proc, pool};
}

// -------------------------------------------------------------------
// Workspace lifecycle -- open, update, close documents
// -------------------------------------------------------------------

build_document :: (doc: *Document, file_id: File_ID, text: string) {
    doc.file_id = file_id;
    doc.buffer = make_buffer(text);
    doc.hash = get_hash(text);
    parse_document(doc, text);
}

open_document :: (workspace: *Workspace, path: string, text: string) -> *Document {
    file_id := get_or_create_file_id(workspace, path);

    existing, found := table_find(*workspace.documents, file_id);
    if found {
        release(*existing.pool);
    }

    doc := New(Document);
    set_allocators(*doc.pool);
    build_document(doc, file_id, text,, get_pool_allocator(*doc.pool));

    table_set(*workspace.documents, file_id, doc);
    workspace.index = make_workspace_index(workspace);
    return doc;
}

update_document :: (workspace: *Workspace, path: string, text: string) -> *Document {
    file_id, found := table_find(*workspace.path_to_id, path);
    if !found return null;

    doc, found_doc := table_find(*workspace.documents, file_id);
    if !found_doc return null;

    hash := get_hash(text);
    if hash == doc.hash return doc;

    release(*doc.pool);
    build_document(doc, file_id, text,, get_pool_allocator(*doc.pool));

    workspace.index = make_workspace_index(workspace);
    return doc;
}

close_document :: (workspace: *Workspace, path: string) {
    file_id, found := table_find(*workspace.path_to_id, path);
    if !found return;

    doc, found_doc := table_find(*workspace.documents, file_id);
    if found_doc {
        release(*doc.pool);
    }

    table_remove(*workspace.documents, file_id);
    table_remove(*workspace.path_to_id, path);
    workspace.index = make_workspace_index(workspace);
}

ascii_fold :: (s: string) -> string {
    result := copy_string(s);
    for i: 0..result.count-1 {
        if result[i] >= #char "A" && result[i] <= #char "Z" {
            result[i] += 32; // A-Z → a-z
        }
    }
    return result;
}

make_workspace_index :: (workspace: *Workspace) -> Workspace_Index {
    index: Workspace_Index;

    for doc: workspace.documents {
        for * block: doc.blocks {
            table_set(*index.blocks_by_id, block.id, block);
        }

        for * ref: doc.refs {
            array := find_or_add(*index.refs_by_target, ref.target);
            array_add(array, ref);
        }
    }

    // Resolve references
    for doc: workspace.documents {
        for * ref: doc.refs {
            if ref.kind == .BLOCK {
                _, ok := table_find(*index.blocks_by_id, ref.target);
                ref.resolved = ok;
            } else {
                ref.resolved = get_file_id_by_name(workspace, ref.target) != 0;
            }
        }
    }

    return index;
}

// -------------------------------------------------------------------
// Path interning -- stable File_IDs for paths
// -------------------------------------------------------------------

get_or_create_file_id :: (workspace: *Workspace, path: string) -> File_ID {
    id, found := table_find(*workspace.path_to_id, path);
    if found return id;

    new_id := cast(File_ID, workspace.paths.count + 1);
    path_copy := copy_string(path);
    array_add(*workspace.paths, path_copy);
    table_set(*workspace.path_to_id, path_copy, new_id);
    return new_id;
}

rename_document :: (workspace: *Workspace, old_path: string, new_path: string) -> bool {
    file_id, found := table_find(*workspace.path_to_id, old_path);
    if !found return false;

    // Refuse if new_path already exists
    existing_id, exists := table_find(*workspace.path_to_id, new_path);
    if exists return false;

    // Update paths array
    index := cast(s64, file_id) - 1;
    workspace.paths[index] = copy_string(new_path);

    // Update hash table
    table_remove(*workspace.path_to_id, old_path);
    table_set(*workspace.path_to_id, workspace.paths[index], file_id);

    // Rebuild index so reference resolution reflects the new path
    workspace.index = make_workspace_index(workspace);

    return true;
}

get_path :: (workspace: *Workspace, id: File_ID) -> string {
    if id == 0 return "";
    return workspace.paths[cast(s64, id) - 1];
}

get_file_id_by_name :: (workspace: *Workspace, name: string) -> File_ID {
    path := name_to_path(name);
    id, ok := table_find(*workspace.path_to_id, path);
    if ok return id;
    return 0;
}

name_to_path :: (name: string) -> string {
    builder: String_Builder;
    append(*builder, name);
    append(*builder, ".md");
    return builder_to_string(*builder);
}

// -------------------------------------------------------------------
// Block ID generation -- transient IDs and validation
// -------------------------------------------------------------------

BLOCK_ID_ALPHABET :: "0123456789abcdefghijklmnopqrstuvwxyz";
BLOCK_ID_LENGTH   :: 7;
BLOCK_ID_BITS     :: BLOCK_ID_LENGTH * 5;
BLOCK_ID_MASK     :: (cast(u64, 1) << BLOCK_ID_BITS) - 1;

BLOCK_ID_VALID :: #run -> [256]bool {
    table: [256]bool;
    for BLOCK_ID_ALPHABET  table[it] = true;
    return table;
}

is_block_id_valid :: (id: string) -> bool {
    if id.count != BLOCK_ID_LENGTH return false;
    for id if !BLOCK_ID_VALID[it] return false;
    return true;
}

encode_block_id :: (value: u64) -> string {
    chars := NewArray(BLOCK_ID_LENGTH, u8);
    for 0..BLOCK_ID_LENGTH-1 {
        chars[it] = BLOCK_ID_ALPHABET[value & 31];
        value >>= 5;
    }
    return to_string(chars.data, chars.count);
}

generate_transient_block_id :: (file_id: File_ID, line: s32) -> string {
    h := fnv1a_hash_bytes(*file_id, size_of(File_ID));
    h  = fnv1a_hash_bytes(*line,    size_of(s32), h);
    return encode_block_id(h & BLOCK_ID_MASK);
}

generate_persistent_block_id :: (workspace: *Workspace) -> string {
    // Generate a random valid block ID and ensure it's unique across the vault.
    for 0..9999 {
        id := encode_block_id(random_get() & BLOCK_ID_MASK);
        existing, found := table_find(*workspace.index.blocks_by_id, id);
        if !found return id;
    }
    // Fallback: should be astronomically unlikely to reach here.
    return encode_block_id(random_get() & BLOCK_ID_MASK);
}

fnv1a_hash_bytes :: (data: *void, len: s64, seed := cast(u64, 0x811c9dc5)) -> u64 {
    h := seed;
    bytes := cast(*u8, data);
    for 0..len-1 {
        h ^= bytes[it];
        h *= 0x100000001b3;
    }
    return h;
}

// -------------------------------------------------------------------
// Vault configuration -- parse vault.ini for format options
// -------------------------------------------------------------------

parse_vault_ini :: (path: string) -> Format_Options, bool {
    result: Format_Options;

    content, ok := read_entire_file(path);
    if !ok return result, false;
    defer free(content);

    in_formatting := false;

    remaining := content;
    while remaining.count > 0 {
        line_end := find_index_from_left(remaining, #char "\n");
        if line_end == -1 line_end = remaining.count;

        line := slice(remaining, 0, line_end);
        remaining = slice(remaining, line_end + 1, remaining.count - line_end - 1);

        trimmed := trim(line);
        if trimmed.count == 0 continue;
        if trimmed[0] == #char ";" continue;

        if trimmed[0] == #char "[" {
            end := find_index_from_left(trimmed, #char "]");
            if end == -1 {
                in_formatting = false;
                continue;
            }
            section := trim(slice(trimmed, 1, end - 1));
            in_formatting = equal_nocase(section, "formatting");
            continue;
        }

        if !in_formatting continue;

        eq := find_index_from_left(trimmed, #char "=");
        if eq == -1 continue;

        key := trim(slice(trimmed, 0, eq));
        value := trim(slice(trimmed, eq + 1, trimmed.count - eq - 1));

        if equal_nocase(key, "list_item_spacing") {
            if equal_nocase(value, "PRESERVE") result.list_item_spacing = .PRESERVE;
            else if equal_nocase(value, "TIGHT") result.list_item_spacing = .TIGHT;
            else if equal_nocase(value, "LOOSE") result.list_item_spacing = .LOOSE;
        } else if equal_nocase(key, "default_unordered_marker") {
            if value.count > 0 result.default_unordered_marker = value[0];
        }
    }

    return result, true;
}

load_vault_config :: (workspace: *Workspace) {
    if workspace.vault_root.count == 0 return;

    ini_path := tprint("%/vault.ini", workspace.vault_root);
    options, ok := parse_vault_ini(ini_path);
    if ok {
        workspace.format_options = options;
    } else {
        workspace.format_options = .{};
    }
}
