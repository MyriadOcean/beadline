import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'song_unit_editor_view_model.dart' show SongUnitEditorState;

mixin EditorTagOperationsMixin on Notifier<SongUnitEditorState> {
  void toggleUserTag(String tagId, bool selected) {
    final updated = Set<String>.from(state.selectedUserTagIds);
    if (selected) {
      updated.add(tagId);
    } else {
      updated.remove(tagId);
    }
    state = state.copyWith(selectedUserTagIds: updated);
  }
}
