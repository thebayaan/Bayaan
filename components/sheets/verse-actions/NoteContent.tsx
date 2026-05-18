import React, {useState, useMemo, useCallback} from 'react';
import {View, TextInput, Pressable, Switch, Text} from 'react-native';
import {ScrollView} from 'react-native-actions-sheet';
import {
  ScaledSheet,
  moderateScale,
  verticalScale,
} from 'react-native-size-matters';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {useAuth} from '@/services/auth/AuthContext';
import {pushLocalNoteToQf} from '@/services/userState/notesSync';
import SkiaVersePreview from '@/components/share/SkiaVersePreview';

interface NoteContentProps {
  verseKey: string;
  surahNumber: number;
  ayahNumber: number;
  verseKeys?: string[];
  rewayah?: import('@/store/mushafSettingsStore').RewayahId;
  onDone: () => void;
}

export const NoteContent: React.FC<NoteContentProps> = ({
  verseKey,
  surahNumber,
  ayahNumber,
  verseKeys,
  rewayah,
  onDone,
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const isRange = verseKeys && verseKeys.length > 1;
  const [noteText, setNoteText] = useState('');
  const [publish, setPublish] = useState(false);
  const [saving, setSaving] = useState(false);

  const {status: authStatus} = useAuth();
  const signedIn = authStatus === 'authenticated';

  const handleSave = useCallback(async () => {
    if (!noteText.trim() || saving) return;
    setSaving(true);

    const allKeys = isRange ? verseKeys! : [verseKey];
    const localNote = await verseAnnotationService.addNote(
      verseKey,
      surahNumber,
      ayahNumber,
      noteText.trim(),
      isRange ? verseKeys : undefined,
      rewayah,
    );
    const store = useVerseAnnotationsStore.getState();
    for (const vk of allKeys) {
      store.addNote(vk);
    }

    // Fire-and-forget QF push (signed-in users only). The user's note is
    // already saved locally — QF failures don't block the UI close. Errors
    // are logged for triage but not surfaced to the user.
    if (signedIn) {
      try {
        await pushLocalNoteToQf(localNote, {publish});
      } catch (err) {
        console.warn('[NoteContent] QF push failed', err);
      }
    }

    setSaving(false);
    onDone();
  }, [
    verseKey,
    verseKeys,
    isRange,
    surahNumber,
    ayahNumber,
    noteText,
    onDone,
    rewayah,
    signedIn,
    publish,
    saving,
  ]);

  const canSave = noteText.trim().length > 0 && !saving;

  return (
    <ScrollView
      keyboardShouldPersistTaps="handled"
      showsVerticalScrollIndicator={false}>
      <View style={styles.previewCard}>
        <SkiaVersePreview
          verseKey={verseKey}
          verseKeys={verseKeys}
          numberOfLines={isRange ? 3 : 2}
          rewayah={rewayah}
        />
      </View>

      <TextInput
        style={styles.textInput}
        value={noteText}
        onChangeText={setNoteText}
        placeholder="Write your note here..."
        placeholderTextColor={Color(theme.colors.textSecondary)
          .alpha(0.5)
          .toString()}
        multiline
        textAlignVertical="top"
        autoFocus
      />

      {signedIn ? (
        <View style={styles.toggleRow}>
          <View style={styles.toggleLabels}>
            <Text style={styles.toggleTitle}>Publish to QuranReflect</Text>
            <Text style={styles.toggleSubtitle}>
              Visible on QF community surfaces under your name
            </Text>
          </View>
          <Switch
            value={publish}
            onValueChange={setPublish}
            trackColor={{
              false: Color(theme.colors.text).alpha(0.15).toString(),
              true: theme.colors.primary,
            }}
          />
        </View>
      ) : null}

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
        <Text style={styles.saveButtonText}>
          {saving
            ? 'Saving…'
            : publish && signedIn
              ? 'Publish reflection'
              : 'Save Note'}
        </Text>
      </Pressable>
    </ScrollView>
  );
};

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
      marginBottom: moderateScale(12),
    },
    toggleRow: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      gap: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(12),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      paddingVertical: moderateScale(10),
      paddingHorizontal: moderateScale(14),
      marginBottom: moderateScale(14),
    },
    toggleLabels: {
      flex: 1,
    },
    toggleTitle: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    toggleSubtitle: {
      fontSize: moderateScale(11),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      marginTop: moderateScale(2),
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
