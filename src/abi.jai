JOT_ABI_VERSION :: 1;

JOT_VERSION_MAJOR :: 0;
JOT_VERSION_MINOR :: 1;
JOT_VERSION_PATCH :: 0;

Jot_Workspace :: u32;

workspace_handles: [..]*Workspace;

get_workspace :: (id: Jot_Workspace) -> *Workspace {
    index := cast(s64, id) - 1;
    if index < 0 || index >= workspace_handles.count return null;
    return workspace_handles[index];
}

#program_export
jot_abi_version :: () -> u32 #c_call {
    return JOT_ABI_VERSION;
}

#program_export
jot_version :: () -> u64 #c_call {
    major := cast(u64, JOT_VERSION_MAJOR);
    minor := cast(u64, JOT_VERSION_MINOR);
    patch := cast(u64, JOT_VERSION_PATCH);
    return (major << 48) | (minor << 32) | patch;
}

#program_export
jot_workspace_create :: () -> Jot_Workspace #c_call {
    push_context {
        workspace := New(Workspace);
        array_add(*workspace_handles, workspace);
        return cast(u32, workspace_handles.count);
    }
}

#program_export
jot_workspace_destroy :: (workspace: Jot_Workspace) #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return;
        // TODO: free documents
        workspace_handles[cast(s64, workspace) - 1] = null;
    }
}

#program_export
jot_workspace_open_document :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, text_data: *u8, text_count: s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        text := to_string(text_data, text_count);
        doc := open_document(w, path, text);
        return ifx doc != null then cast(s32, 1) else 0;
    }
}

#program_export
jot_workspace_update_document :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, text_data: *u8, text_count: s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        text := to_string(text_data, text_count);
        doc := update_document(w, path, text);
        return ifx doc != null then cast(s32, 1) else 0;
    }
}

#program_export
jot_workspace_close_document :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32) #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return;
        path := to_string(path_data, path_count);
        close_document(w, path);
    }
}

#program_export
jot_workspace_get_definition :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, row: s32, col: s32, out_file_id: *u32, out_start_row: *s32, out_start_col: *s32, out_end_row: *s32, out_end_col: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        pos := Position.{row, col};

        loc, ok := get_definition(w, path, pos);
        if !ok return 0;
        out_file_id.* = cast(u32, loc.file_id);
        out_start_row.* = loc.range.start.row;
        out_start_col.* = loc.range.start.col;
        out_end_row.* = loc.range.end.row;
        out_end_col.* = loc.range.end.col;
        return 1;
    }
}

#program_export
jot_workspace_get_hover :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, row: s32, col: s32, out_data: **u8, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        pos := Position.{row, col};
        content, ok := get_hover_content(w, path, pos);
        if !ok return 0;
        out_data.* = content.data;
        out_count.* = xx content.count;
        return 1;
    }
}

Jot_Location :: struct {
    file_id:     u32;
    start_row:   s32;
    start_col:   s32;
    end_row:     s32;
    end_col:     s32;
}

Jot_Code_Lens :: struct {
    start_row:       s32;
    start_col:       s32;
    end_row:         s32;
    end_col:         s32;
    is_file:         s32;
    reference_count: s32;
}

#program_export
jot_workspace_get_code_lenses :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, out_items: **Jot_Code_Lens, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        lenses := get_code_lenses(w, path);

        result: [..]Jot_Code_Lens;
        result.allocator = temp;
        for lens: lenses {
            jl: Jot_Code_Lens;
            if !lens.is_file {
                jl.start_row = lens.range.start.row;
                jl.start_col = lens.range.start.col;
                jl.end_row   = lens.range.end.row;
                jl.end_col   = lens.range.end.col;
            }
            jl.is_file         = cast(s32, ifx lens.is_file then 1 else 0);
            jl.reference_count = xx lens.reference_count;
            array_add(*result, jl);
        }

        out_items.* = result.data;
        out_count.* = xx result.count;
        return 1;
    }
}

Jot_Highlight_Token :: struct {
    start_row: s32;
    start_col: s32;
    end_row:   s32;
    end_col:   s32;
    kind:      s32;
    resolved:  s32;
}

#program_export
jot_workspace_get_highlights :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, out_items: **Jot_Highlight_Token, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        tokens := get_highlights(w, path);

        result: [..]Jot_Highlight_Token;
        result.allocator = temp;
        for token: tokens {
            jt: Jot_Highlight_Token;
            jt.start_row = token.range.start.row;
            jt.start_col = token.range.start.col;
            jt.end_row   = token.range.end.row;
            jt.end_col   = token.range.end.col;
            jt.kind      = cast(s32, token.kind);
            jt.resolved  = cast(s32, ifx token.resolved then 1 else 0);
            array_add(*result, jt);
        }

        out_items.* = result.data;
        out_count.* = xx result.count;
        return 1;
    }
}

Jot_Completion_Target :: struct {
    kind:      s32;
    start_row: s32;
    start_col: s32;
    end_row:   s32;
    end_col:   s32;
    query_data:  *u8;
    query_count: s32;
    has_closer:  s32;
}

#program_export
jot_workspace_get_completion_target :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, row: s32, col: s32, out: *Jot_Completion_Target) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        doc := get_document_by_path(w, path);
        if !doc return 0;

        target, ok := parse_completion_target(doc.buffer, Position.{row, col});
        if !ok return 0;

        out.kind      = cast(s32, target.kind);
        out.start_row = target.range.start.row;
        out.start_col = target.range.start.col;
        out.end_row   = target.range.end.row;
        out.end_col   = target.range.end.col;
        out.query_data  = target.text.data;
        out.query_count = xx target.text.count;
        out.has_closer  = cast(s32, ifx target.has_closer then 1 else 0);
        return 1;
    }
}

Jot_File_Creation_Candidate :: struct {
    target_data:        *u8;
    target_count:       s32;
    relative_path_data:  *u8;
    relative_path_count: s32;
    absolute_path_data:  *u8;
    absolute_path_count: s32;
    start_row:          s32;
    start_col:          s32;
    end_row:            s32;
    end_col:            s32;
}

#program_export
jot_workspace_get_file_creation_candidate :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, row: s32, col: s32, out: *Jot_File_Creation_Candidate) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        pos := Position.{row, col};

        candidate, ok := get_file_creation_candidate(w, path, pos);
        if !ok return 0;

        out.target_data        = candidate.target.data;
        out.target_count       = xx candidate.target.count;
        out.relative_path_data  = candidate.relative_path.data;
        out.relative_path_count = xx candidate.relative_path.count;
        out.absolute_path_data  = candidate.absolute_path.data;
        out.absolute_path_count = xx candidate.absolute_path.count;
        out.start_row          = candidate.range.start.row;
        out.start_col          = candidate.range.start.col;
        out.end_row            = candidate.range.end.row;
        out.end_col            = candidate.range.end.col;
        return 1;
    }
}

Jot_Link_Target :: struct {
    name_data:  *u8;
    name_count: s32;
    path_data:  *u8;
    path_count: s32;
}

#program_export
jot_workspace_get_link_targets :: (workspace: Jot_Workspace, out_items: **Jot_Link_Target, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        items := get_link_targets(w);

        result: [..]Jot_Link_Target;
        result.allocator = temp;
        for item: items {
            jt: Jot_Link_Target;
            jt.name_data  = item.label.data;
            jt.name_count = xx item.label.count;
            jt.path_data  = item.replacement.data;
            jt.path_count = xx item.replacement.count;
            array_add(*result, jt);
        }

        out_items.* = result.data;
        out_count.* = xx result.count;
        return 1;
    }
}

Jot_Block_Candidate :: struct {
    block_id_data:     *u8;
    block_id_count:    s32;
    line_data:         *u8;
    line_count:        s32;
    file_path_data:    *u8;
    file_path_count:   s32;
    is_same_file:      s32;
    has_persistent_id: s32;
    insertion_row:     s32;
    insertion_col:     s32;
}

#program_export
jot_workspace_get_block_candidates :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, query_data: *u8, query_count: s32, max_results: s32, out_items: **Jot_Block_Candidate, out_count: *s32, out_total_available: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path  := to_string(path_data, path_count);
        query := to_string(query_data, query_count);
        doc := get_document_by_path(w, path);
        if !doc return 0;
        lines, total := get_block_candidates(w, path, query, max_results);

        result: [..]Jot_Block_Candidate;
        result.allocator = temp;
        for line: lines {
            jc: Jot_Block_Candidate;
            jc.block_id_data     = line.block_id.data;
            jc.block_id_count    = xx line.block_id.count;
            jc.line_data         = line.line_text.data;
            jc.line_count        = xx line.line_text.count;
            jc.file_path_data    = line.file_path.data;
            jc.file_path_count   = xx line.file_path.count;
            jc.is_same_file      = cast(s32, ifx line.file_id == doc.file_id then 1 else 0);
            jc.has_persistent_id = cast(s32, ifx line.has_persistent_id then 1 else 0);
            jc.insertion_row     = line.insertion_row;
            jc.insertion_col     = line.insertion_col;
            array_add(*result, jc);
        }

        out_items.* = result.data;
        out_count.* = xx result.count;
        out_total_available.* = xx total;
        return 1;
    }
}

#program_export
jot_workspace_get_references :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, row: s32, col: s32, out_items: **Jot_Location, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        pos := Position.{row, col};
        locs := get_references_to(w, path, pos);
        // locs.data is temp memory; Lua wrapper copies before next FFI call
        out_items.* = cast(*Jot_Location) locs.data;
        out_count.* = xx locs.count;
        return 1;
    }
}

Jot_Rename_Edit :: struct {
    file_id:        u32;
    start_row:      s32;
    start_col:      s32;
    end_row:        s32;
    end_col:        s32;
    new_text_data:  *u8;
    new_text_count: s32;
}

Jot_File_Rename :: struct {
    src_file_id:     u32;
    dst_name_data:   *u8;
    dst_name_count:  s32;
}

#program_export
jot_workspace_get_rename_changes :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, row: s32, col: s32, new_name_data: *u8, new_name_count: s32, out_edits: **Jot_Rename_Edit, out_edit_count: *s32, out_renames: **Jot_File_Rename, out_rename_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        pos := Position.{row, col};
        new_name := to_string(new_name_data, new_name_count);
        changeset := get_rename_changes(w, path, pos, new_name);

        // Build flat Jot_Rename_Edit array
        edit_result: [..]Jot_Rename_Edit;
        edit_result.allocator = temp;
        for edit: changeset.edits {
            je: Jot_Rename_Edit;
            je.file_id        = cast(u32, edit.file_id);
            je.start_row      = edit.range.start.row;
            je.start_col      = edit.range.start.col;
            je.end_row        = edit.range.end.row;
            je.end_col        = edit.range.end.col;
            je.new_text_data  = edit.new_text.data;
            je.new_text_count = xx edit.new_text.count;
            array_add(*edit_result, je);
        }
        out_edits.* = edit_result.data;
        out_edit_count.* = xx edit_result.count;

        // Build flat Jot_File_Rename array
        rename_result: [..]Jot_File_Rename;
        rename_result.allocator = temp;
        for rename: changeset.file_renames {
            jr: Jot_File_Rename;
            jr.src_file_id    = cast(u32, rename.src_file_id);
            jr.dst_name_data  = rename.dst_name.data;
            jr.dst_name_count = xx rename.dst_name.count;
            array_add(*rename_result, jr);
        }
        out_renames.* = rename_result.data;
        out_rename_count.* = xx rename_result.count;

        return 1;
    }
}

#program_export
jot_workspace_rename_document :: (workspace: Jot_Workspace, old_path_data: *u8, old_path_count: s32, new_path_data: *u8, new_path_count: s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        old_path := to_string(old_path_data, old_path_count);
        new_path := to_string(new_path_data, new_path_count);
        ok := rename_document(w, old_path, new_path);
        return cast(s32, ifx ok then 1 else 0);
    }
}

#program_export
jot_workspace_get_path :: (workspace: Jot_Workspace, file_id: u32, out_data: **u8, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := get_path(w, cast(File_ID, file_id));
        if path.count == 0 return 0;
        out_data.* = path.data;
        out_count.* = xx path.count;
        return 1;
    }
}

Jot_Diagnostic :: struct {
    start_row: s32;
    start_col: s32;
    end_row:   s32;
    end_col:   s32;
    severity:  s32;
    code_data: *u8;
    code_count: s32;
    message_data: *u8;
    message_count: s32;
}

#program_export
jot_workspace_get_diagnostic_count :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        diagnostics := get_document_diagnostics(w, path);
        return xx diagnostics.count;
    }
}

#program_export
jot_workspace_get_diagnostic :: (workspace: Jot_Workspace, path_data: *u8, path_count: s32, index: s32, out: *Jot_Diagnostic) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        path := to_string(path_data, path_count);
        diagnostics := get_document_diagnostics(w, path);
        if index < 0 || index >= diagnostics.count return 0;

        d := diagnostics[index];
        out.start_row  = d.range.start.row;
        out.start_col  = d.range.start.col;
        out.end_row    = d.range.end.row;
        out.end_col    = d.range.end.col;
        out.severity   = xx d.severity;
        out.code_data  = d.code.data;
        out.code_count = xx d.code.count;
        out.message_data  = d.message.data;
        out.message_count = xx d.message.count;
        return 1;
    }
}

Jot_Text_Edit :: struct {
    start_row:      s32;
    start_col:      s32;
    end_row:        s32;
    end_col:        s32;
    new_text_data:  *u8;
    new_text_count: s32;
}

#program_export
jot_format_text :: (text_data: *u8, text_count: s32, out_items: **Jot_Text_Edit, out_count: *s32) -> s32 #c_call {
    push_context {
        text := to_string(text_data, text_count);
        doc: Document;
        build_document(*doc, 0, text);

        edits := format_document(*doc, .{});

        result: [..]Jot_Text_Edit;
        result.allocator = temp;
        for edit: edits {
            je: Jot_Text_Edit;
            je.start_row      = edit.range.start.row;
            je.start_col      = edit.range.start.col;
            je.end_row        = edit.range.end.row;
            je.end_col        = edit.range.end.col;
            je.new_text_data  = edit.new_text.data;
            je.new_text_count = xx edit.new_text.count;
            array_add(*result, je);
        }

        out_items.* = result.data;
        out_count.* = xx result.count;
        return 1;
    }
}

Jot_Format_Options :: struct {
    list_item_spacing:        s32;  // 1=PRESERVE, 2=TIGHT, 3=LOOSE
    default_unordered_marker: s8;   // '-', '*', '+', etc.
}

#program_export
jot_workspace_set_vault_root :: (workspace: Jot_Workspace, root_data: *u8, root_count: s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        w.vault_root = copy_string(to_string(root_data, root_count));
        load_vault_config(w);
        return 1;
    }
}

#program_export
jot_workspace_get_format_options :: (workspace: Jot_Workspace, out: *Jot_Format_Options) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        out.list_item_spacing        = cast(s32, w.format_options.list_item_spacing);
        out.default_unordered_marker = cast(s8,  w.format_options.default_unordered_marker);
        return 1;
    }
}

#program_export
jot_workspace_reload_format_options :: (workspace: Jot_Workspace) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;
        load_vault_config(w);
        return 1;
    }
}

#program_export
jot_workspace_format_text :: (workspace: Jot_Workspace, text_data: *u8, text_count: s32, out_items: **Jot_Text_Edit, out_count: *s32) -> s32 #c_call {
    push_context {
        w := get_workspace(workspace);
        if !w return 0;

        text := to_string(text_data, text_count);
        doc: Document;
        build_document(*doc, 0, text);

        edits := format_document(*doc, w.format_options);

        result: [..]Jot_Text_Edit;
        result.allocator = temp;
        for edit: edits {
            je: Jot_Text_Edit;
            je.start_row      = edit.range.start.row;
            je.start_col      = edit.range.start.col;
            je.end_row        = edit.range.end.row;
            je.end_col        = edit.range.end.col;
            je.new_text_data  = edit.new_text.data;
            je.new_text_count = xx edit.new_text.count;
            array_add(*result, je);
        }

        out_items.* = result.data;
        out_count.* = xx result.count;
        return 1;
    }
}

#import "Basic";
#import "File";
#import "Hash";
#import "Hash_Table";
#import "Pool";
#import "Random";
#import "Sort";
#import "String";

Jaidown :: #import "jaidown";

#load "core.jai";
#load "markdown/block_id.jai";
#load "markdown/block_ref.jai";
#load "markdown/markdown.jai";
#load "markdown/format.jai";
