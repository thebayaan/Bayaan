import React, {useState, useMemo, useCallback, useRef} from 'react'; // @ai
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {selectionPlaybackKeys} from '@/components/share/rewayahVerseSelection'; // @ai
import {View, TextInput, Pressable, Text} from 'react-native';
import {SheetFooter, SheetScrollView} from './sheetGestures';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import SkiaVersePreview from '@/components/share/SkiaVersePreview';
// @ai-start
import {useTranslation} from 'react-i18next';
import {
  selectionPreviewProps,
  type ReadyVerseSelection,
} from '@/components/share/rewayahVerseSelection';
import {addSelectionNote} from './selectionAnnotations';
// @ai-end

interface NoteContentProps {
  // @ai-start
  /**
   * The selected verses in their rewayah's own numbering (decision 3; see
   * components/share/rewayahVerseSelection.ts). The note is stored by Hafs
   * anchors (verse-units contract section 3): verse_key = the first verse's
   * anchor, verse_keys = every verse's anchor for a range, with the
   * selection's rewayah. Hafs: the Hafs keys, exactly as before.
   */
  selection: ReadyVerseSelection;
  // @ai-end
  onDone: () => void;
  isScopeCurrent: () => boolean;
}

// @ai-start
export const NoteContent: React.FC<NoteContentProps> = ({
  selection, // @ai
  onDone,
  isScopeCurrent,
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation('sheets');
  // @ai-start
  const {rewayah} = selection;
  const isRange = selection.anchors.length > 1;
  // @ai-end
  const [noteText, setNoteText] = useState('');
  // @ai-start
  // The sheet stays tappable while it hides, and each tap on Save added the
  // note again. The ref stops a second tap before the button re-renders.
  const savingRef = useRef(false);
  const [saving, setSaving] = useState(false);
  // @ai-end

  const handleSave = useCallback(async () => {
    if (!isScopeCurrent() || !noteText.trim()) return;

    // @ai-start
    if (selection.anchors.length === 0) return;
    if (savingRef.current) return;
    savingRef.current = true;
    setSaving(true);
    try {
      await addSelectionNote(selection, noteText.trim());
      // @ai-start
      qfAction('note_saved', {
        ayah_key: selectionPlaybackKeys(selection).firstHafsKey,
      });
      // @ai-end
    } catch (error) {
      // Nothing was saved: let the reader try again.
      savingRef.current = false;
      setSaving(false);
      throw error;
    }
    // @ai-end
    onDone();
  }, [selection, noteText, onDone, isScopeCurrent]); // @ai

  const canSave = noteText.trim().length > 0 && !saving; // @ai

  return (
    <SheetScrollView
      keyboardShouldPersistTaps="handled"
      showsVerticalScrollIndicator={false}>
      <View style={styles.previewCard}>
        {/* @ai: the selected verses, each with its own marker */}
        <SkiaVersePreview
          {...selectionPreviewProps(selection)}
          numberOfLines={isRange ? 3 : 2}
          rewayah={rewayah}
        />
      </View>

      <TextInput
        style={styles.textInput}
        value={noteText}
        onChangeText={setNoteText}
        placeholder={t('note.placeholder')}
        placeholderTextColor={Color(theme.colors.textSecondary)
          .alpha(0.5)
          .toString()}
        multiline
        textAlignVertical="top"
        autoFocus
      />

      {/* The sheet never drags from Save, so a tap on it is always a tap. */}
      <SheetFooter>
        <Pressable
          style={({pressed}) => [
            styles.saveButton,
            !canSave && styles.saveButtonDisabled,
            pressed && canSave && {opacity: 0.85},
          ]}
          onPress={handleSave}
          disabled={!canSave}>
          <Feather
            name="save"
            size={moderateScale(16)}
            color={theme.colors.text}
          />
          <Text style={styles.saveButtonText}>{t('note.save')}</Text>
        </Pressable>
      </SheetFooter>
    </SheetScrollView>
  );
};
// @ai-end

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    previewCard: {
      backgroundColor: Color(theme.colors.text).alpha(0.03).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.05).toString(),
      padding: moderateScale(14),
      marginBottom: moderateScale(14),
    },
    textInput: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      padding: moderateScale(14),
      minHeight: verticalScale(120),
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
      marginBottom: moderateScale(16),
    },
    saveButton: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.1).toString(),
      paddingVertical: verticalScale(13),
      gap: moderateScale(8),
    },
    saveButtonDisabled: {
      opacity: 0.35,
    },
    saveButtonText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
  });
