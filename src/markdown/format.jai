Formatting_Context :: struct {
    doc: *Document;
    options: Format_Options;
}

Outline_Level :: struct {
    owner: *Jaidown.Node; // Document or ListItem
    indent_column: s64;
}

Outline_Marker :: struct {
    ordered: bool;
    char:    u8;
    start:   int;
}

format_document :: (doc: *Document, options: Format_Options) -> []Text_Edit {
    edits: [..]Text_Edit;
    edits.allocator = temp;

    ctx: Formatting_Context;
    ctx.doc = doc;
    ctx.options = options;

    if doc.doc_node && doc.doc_node.first_child {
        root_level: Outline_Level;
        root_level.owner = doc.doc_node;
        root_level.indent_column = 0;

        emit_outline_level_edits(*ctx, *edits, root_level);
    }

    sort_edits(*ctx, edits);
    assert_non_overlapping_edits(*ctx, edits);

    return edits;
}

emit_outline_level_edits :: (ctx: *Formatting_Context, edits: *[..]Text_Edit, level: Outline_Level) {
    owner := level.owner;
    assert(owner.kind == Jaidown.NODE_KIND_DOCUMENT || owner.kind == Jaidown.NODE_KIND_LIST_ITEM);

    marker: Outline_Marker;
    marker.ordered = false;
    marker.char = ctx.options.default_unordered_marker;
    marker.start = 1;

    found_marker := false;
    head_last_child: *Jaidown.Node;
    child := owner.first_child;

    if owner.kind == Jaidown.NODE_KIND_LIST_ITEM {
        while child && child.kind != Jaidown.NODE_KIND_LIST {
            head_last_child = child;
            child = child.next;
        }
        assert(child != null);
    }

    logical_items: [..]*Jaidown.Node;
    logical_items.allocator = temp;

    while child {
        if child.kind == Jaidown.NODE_KIND_LIST {
            list := cast(*Jaidown.List_Node, child);
            if !found_marker {
                marker.ordered = list.ordered;
                marker.char    = list.marker_char;
                marker.start   = list.start;
                found_marker = true;
            }
            item := list.first_child;
            while item {
                array_add(*logical_items, item);
                item = item.next;
            }
        } else {
            array_add(*logical_items, child);
        }
        child = child.next;
    }

    previous_item: *Jaidown.Node;
    for item, item_index: logical_items {
        if previous_item || head_last_child {
            left := ifx previous_item then previous_item else head_last_child;
            left_range  := get_node_range(left);
            right_range := get_node_range(item);

            gap_range: Range;
            gap_range.start = .{row = xx left_range.end.row,   col = xx left_range.end.col};
            gap_range.end   = .{row = xx right_range.start.row, col = 0};

            if ctx.options.list_item_spacing != .PRESERVE {
                separator := ifx ctx.options.list_item_spacing == .LOOSE then "\n\n" else "\n";
                add_edit_if_changed(ctx, edits, gap_range, separator);
            }
        }

        item_range := get_node_range(item);
        line := get_line(ctx.doc.buffer, item_range.start.row);

        content_start: s64 = 0;
        while content_start < line.count && is_space(line[content_start]) {
            content_start += 1;
        }

        is_empty_list_item := false;
        if item.kind == Jaidown.NODE_KIND_LIST_ITEM {
            list_item := cast(*Jaidown.List_Item_Node, item);
            content_start += list_item.marker_length;
            if content_start > line.count content_start = line.count;

            while content_start < line.count && is_space(line[content_start]) && !is_any(line[content_start], "\r\n") {
                content_start += 1;
            }

            is_empty_list_item = content_start >= line.count || is_any(line[content_start], "\r\n");
        }

        prefix_range: Range;
        prefix_range.start = .{row = xx item_range.start.row, col = 0};
        prefix_range.end   = .{row = xx item_range.start.row, col = xx content_start};

        prefix_builder: String_Builder;
        append(*prefix_builder, repeat_char(#char " ", level.indent_column));
        if marker.ordered print_to_builder(*prefix_builder, "%", marker.start + item_index);
        append(*prefix_builder, string.{1, *marker.char});
        if !is_empty_list_item append(*prefix_builder, #char " ");

        code_block: *Jaidown.Code_Block_Node;
        if item.kind == Jaidown.NODE_KIND_CODE_BLOCK {
            code_block = cast(*Jaidown.Code_Block_Node, item);
        } else if item.kind == Jaidown.NODE_KIND_LIST_ITEM && item.first_child && item.first_child.kind == Jaidown.NODE_KIND_CODE_BLOCK {
            code_block = cast(*Jaidown.Code_Block_Node, item.first_child);
        }

        if code_block && !code_block.fence_char {
            for 0..Jaidown.CODE_BLOCK_INDENT_WIDTH-1 {
                append(*prefix_builder, #char " ");
            }
        }

        prefix_text := builder_to_string(*prefix_builder,, temp);
        add_edit_if_changed(ctx, edits, prefix_range, prefix_text);

        if code_block {
            code_block_range := get_node_range(code_block);
            for line_index: code_block_range.start.row+1..code_block_range.end.row {
                line := get_line(ctx.doc.buffer, line_index);

                space_end: s64 = 0;
                while space_end < line.count && is_any(line[space_end], " \t") {
                    space_end += 1;
                }

                is_blank := space_end >= line.count || is_line_end_char(line[space_end]);
                if (is_blank && space_end > 0) || (!is_blank && space_end != prefix_text.count) {
                    line_range: Range;
                    line_range.start = .{row = xx line_index, col = 0};
                    line_range.end   = .{row = xx line_index, col = xx space_end};

                    new_indent := ifx is_blank then "" else repeat_char(#char " ", prefix_text.count);
                    add_edit_if_changed(ctx, edits, line_range, new_indent);
                }
            }
        }

        if item.kind == Jaidown.NODE_KIND_LIST_ITEM {
            child := item.first_child;
            while child {
                if child.kind == Jaidown.NODE_KIND_LIST {
                    child_level: Outline_Level;
                    child_level.owner = item;
                    child_level.indent_column = prefix_text.count;
                    emit_outline_level_edits(ctx, edits, child_level);
                    break;
                }
                child = child.next;
            }
        }

        previous_item = item;
    }
}

add_edit_if_changed :: (ctx: *Formatting_Context, edits: *[..]Text_Edit, range: Range, new_text: string) {
    start_offset := position_to_offset(ctx.doc.buffer, range.start);
    end_offset   := position_to_offset(ctx.doc.buffer, range.end);
    assert(end_offset >= start_offset);

    old_text := slice(ctx.doc.buffer.text, start_offset, end_offset - start_offset);
    if old_text == new_text return;

    edit: Text_Edit;
    edit.range = range;
    edit.new_text = copy_string(new_text);
    array_add(edits, edit);
}

sort_edits :: (ctx: *Formatting_Context, edits: []Text_Edit) {
    i := 1;
    while i < edits.count {
        edit := edits[i];
        offset := position_to_offset(ctx.doc.buffer, edit.range.start);

        j := i;
        while j > 0 {
            previous := edits[j - 1];
            previous_offset := position_to_offset(ctx.doc.buffer, previous.range.start);
            if previous_offset <= offset break;

            edits[j] = previous;
            j -= 1;
        }

        edits[j] = edit;
        i += 1;
    }
}

assert_non_overlapping_edits :: (ctx: *Formatting_Context, edits: []Text_Edit) {
    if edits.count <= 1 return;

    previous := edits[0];

    for edit, index: edits {
        if index == 0 continue;

        previous_start := position_to_offset(ctx.doc.buffer, previous.range.start);
        previous_end   := position_to_offset(ctx.doc.buffer, previous.range.end);
        current_start  := position_to_offset(ctx.doc.buffer, edit.range.start);

        assert(previous_end <= current_start);
        assert(previous_start != current_start);

        previous = edit;
    }
}

repeat_char :: (char: u8, width: s64) -> string {
    assert(width >= 0);
    if !width return "";

    result := alloc_string(width);
    for 0..result.count-1  result[it] = char;
    return result;
}

is_line_end_char :: (c: u8) -> bool {
    return c == #char "\n" || c == #char "\r";
}
