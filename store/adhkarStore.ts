import {markLibraryEdited} from '@/services/library/libraryEdits';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {create} from 'zustand';
import {
  adhkarService,
  AdhkarCategory,
  Dhikr,
  AdhkarBroadTag,
  SavedDhikr,
  SuperCategory,
} from '@/services/adhkar/AdhkarService';

interface AdhkarState {
  // Categories
  allCategories: AdhkarCategory[];
  groupedCategories: Record<AdhkarBroadTag, AdhkarCategory[]>;

  // Super Categories (Life With Allah-style groupings)
  mainSuperCategories: SuperCategory[];
  otherSuperCategories: SuperCategory[];
  superCategoriesLoaded: boolean;

  // Current selections
  selectedCategory: AdhkarCategory | null;
  adhkarInCategory: Dhikr[];
  currentDhikr: Dhikr | null;
  currentDhikrIndex: number;

  // Saved adhkar (Set of dhikr IDs)
  savedIds: Set<string>;

  // Tasbeeh counts by count key (plain dhikr id, or `<superId>:<dhikrId>`
  // for the morning and evening lists; see dhikrCountKey)
  dhikrCounts: Record<string, number>;
  // @ai-start
  // The local day dhikrCounts are for (Date#toDateString, the way the
  // database tells days apart): the day they were loaded or last reloaded.
  // null until they are loaded.
  dhikrCountsDay: string | null;
  // @ai-end

  // Loading states
  loading: boolean;
  categoriesLoaded: boolean;
  error: string | null;
  isLoading: boolean; // Internal flag to prevent concurrent loads

  // Actions
  loadCategories: () => Promise<void>;
  loadSuperCategories: () => Promise<void>;
  selectCategory: (categoryId: string) => Promise<void>;
  setCurrentDhikr: (dhikr: Dhikr, index: number) => void;
  navigateToDhikr: (direction: 'prev' | 'next') => void;
  getSuperCategoryById: (id: string) => SuperCategory | undefined;

  // Saved
  /** `category`: the list it was saved from, for analytics. @ai */
  toggleSaved: (dhikrId: string, category?: string) => Promise<void>;
  loadSaved: () => Promise<void>;

  // Tasbeeh
  // @ai-start
  // Loads today's counts unless the ones held are already today's (the
  // local day changed, or nothing was loaded yet). Resolves true when it
  // loaded them.
  refreshCountsForToday: (now?: Date) => Promise<boolean>;
  // @ai-end
  incrementCount: (countKey: string) => Promise<number>;
  resetCount: (countKey: string) => Promise<void>;
  getCount: (countKey: string) => number;

  // Direct adhkar list setter (for super category navigation)
  setAdhkarList: (
    adhkar: Dhikr[],
    categoryTitles?: Record<string, string>,
  ) => void;

  // Category title lookup (for dhikr reader)
  categoryTitlesMap: Record<string, string>;
  getCategoryTitle: (categoryId: string) => string | undefined;

  // Reset
  reset: () => void;
}

// Initial grouped categories with all broad tags
const initialGroupedCategories: Record<AdhkarBroadTag, AdhkarCategory[]> = {
  daily: [],
  prayer: [],
  protection: [],
  health: [],
  travel: [],
  food: [],
  social: [],
  nature: [],
  spiritual: [],
  home: [],
  clothing: [],
  general: [],
};

export const useAdhkarStore = create<AdhkarState>((set, get) => ({
  // Initial state
  allCategories: [],
  groupedCategories: initialGroupedCategories,
  mainSuperCategories: [],
  otherSuperCategories: [],
  superCategoriesLoaded: false,
  selectedCategory: null,
  adhkarInCategory: [],
  currentDhikr: null,
  currentDhikrIndex: 0,
  savedIds: new Set<string>(),
  dhikrCounts: {},
  dhikrCountsDay: null, // @ai
  categoryTitlesMap: {},
  loading: true, // Start as loading to indicate we haven't loaded yet
  categoriesLoaded: false,
  error: null,
  isLoading: false, // Internal flag to prevent concurrent loads

  // Load all categories from database
  loadCategories: async () => {
    // Prevent concurrent loads
    if (get().isLoading) {
      return;
    }

    try {
      set({loading: true, error: null, isLoading: true});

      // Load categories and grouped categories in parallel
      const [allCategories, groupedCategories] = await Promise.all([
        adhkarService.getAllCategories(),
        adhkarService.getGroupedCategories(),
      ]);

      // Load saved adhkar
      const saved = await adhkarService.getSaved();
      const savedIds = new Set(saved.map((s: SavedDhikr) => s.dhikrId));

      // Load counts (this can be slow, so we do it after categories are loaded)
      // @ai: the day is taken first, so a load across midnight reloads later
      const countsDay = new Date().toDateString();
      const counts = await adhkarService.getAllCounts();

      set({
        allCategories,
        groupedCategories,
        savedIds,
        dhikrCounts: counts,
        dhikrCountsDay: countsDay, // @ai
        loading: false,
        categoriesLoaded: true,
        isLoading: false,
      });

      // Also load super categories
      await get().loadSuperCategories();
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to load categories';
      set({error: errorMessage, loading: false, isLoading: false});
    }
  },

  // Load super categories from database
  loadSuperCategories: async () => {
    try {
      const [mainSuperCategories, otherSuperCategories] = await Promise.all([
        adhkarService.getSuperCategoriesBySection('main'),
        adhkarService.getSuperCategoriesBySection('other'),
      ]);

      set({
        mainSuperCategories,
        otherSuperCategories,
        superCategoriesLoaded: true,
      });
    } catch (err) {
      console.error('Failed to load super categories:', err);
    }
  },

  // Get super category by ID
  getSuperCategoryById: (id: string) => {
    const {mainSuperCategories, otherSuperCategories} = get();
    return (
      mainSuperCategories.find(cat => cat.id === id) ||
      otherSuperCategories.find(cat => cat.id === id)
    );
  },

  // Select a category and load its adhkar
  selectCategory: async (categoryId: string) => {
    try {
      set({error: null});

      // Find the category from allCategories
      const category = get().allCategories.find(c => c.id === categoryId);
      if (!category) {
        throw new Error('Category not found');
      }

      // Load adhkar in this category
      const adhkar = await adhkarService.getAdhkarInCategory(categoryId);

      set({
        selectedCategory: category,
        adhkarInCategory: adhkar,
        currentDhikr: adhkar.length > 0 ? adhkar[0] : null,
        currentDhikrIndex: 0,
      });
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to select category';
      set({error: errorMessage});
    }
  },

  // Set the current dhikr being viewed
  setCurrentDhikr: (dhikr: Dhikr, index: number) => {
    set({
      currentDhikr: dhikr,
      currentDhikrIndex: index,
    });
  },

  // Navigate to previous or next dhikr
  navigateToDhikr: (direction: 'prev' | 'next') => {
    const {adhkarInCategory, currentDhikrIndex} = get();

    if (adhkarInCategory.length === 0) return;

    let newIndex: number;
    if (direction === 'prev') {
      // Wrap around to the end if at the beginning
      newIndex =
        currentDhikrIndex > 0
          ? currentDhikrIndex - 1
          : adhkarInCategory.length - 1;
    } else {
      // Wrap around to the beginning if at the end
      newIndex =
        currentDhikrIndex < adhkarInCategory.length - 1
          ? currentDhikrIndex + 1
          : 0;
    }

    set({
      currentDhikr: adhkarInCategory[newIndex],
      currentDhikrIndex: newIndex,
    });
  },

  // Toggle saved status for a dhikr
  toggleSaved: async (dhikrId: string, category?: string) => {
    try {
      set({error: null});

      const isSaved = await adhkarService.toggleSaved(dhikrId);
      markLibraryEdited();
      // @ai-start
      qfAction(isSaved ? 'dhikr_saved' : 'dhikr_unsaved', {
        dhikr_id: dhikrId,
        ...(category ? {category} : {}),
      });
      // @ai-end

      // Update savedIds Set immutably
      const currentSavedIds = get().savedIds;
      const newSavedIds = new Set(currentSavedIds);

      if (isSaved) {
        newSavedIds.add(dhikrId);
      } else {
        newSavedIds.delete(dhikrId);
      }

      set({savedIds: newSavedIds});
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to toggle saved';
      set({error: errorMessage});
    }
  },

  // Load all saved adhkar from database
  loadSaved: async () => {
    try {
      set({error: null});

      const saved = await adhkarService.getSaved();
      const savedIds = new Set(saved.map((s: SavedDhikr) => s.dhikrId));

      set({savedIds});
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to load saved';
      set({error: errorMessage});
    }
  },

  // @ai-start
  // The counts are loaded once, at launch, and the app can stay in memory
  // over midnight. Yesterday's numbers must go before today's are added to
  // them or shown as today's (the Tasbeeh widget showed 0 after syncing a
  // day that ended on the same total as the day before).
  refreshCountsForToday: async (now: Date = new Date()) => {
    const today = now.toDateString();
    if (get().dhikrCountsDay === today) return false;
    const counts = await adhkarService.getAllCounts();
    set({dhikrCounts: counts, dhikrCountsDay: today});
    return true;
  },
  // @ai-end

  // Increment tasbeeh count for a dhikr
  incrementCount: async (countKey: string) => {
    try {
      set({error: null});

      await get().refreshCountsForToday(); // @ai
      const newCount = await adhkarService.incrementDhikrCount(countKey);

      // Update counts immutably
      set(state => ({
        dhikrCounts: {
          ...state.dhikrCounts,
          [countKey]: newCount,
        },
      }));

      return newCount;
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to increment count';
      set({error: errorMessage});
      return get().dhikrCounts[countKey] ?? 0;
    }
  },

  // Reset tasbeeh count for a dhikr
  resetCount: async (countKey: string) => {
    try {
      set({error: null});

      await get().refreshCountsForToday(); // @ai
      await adhkarService.resetDhikrCount(countKey);

      // Update counts immutably
      set(state => {
        const newCounts = {...state.dhikrCounts};
        delete newCounts[countKey];
        return {dhikrCounts: newCounts};
      });
    } catch (err) {
      const errorMessage =
        err instanceof Error ? err.message : 'Failed to reset count';
      set({error: errorMessage});
    }
  },

  // Get the current count for a dhikr (synchronous, from cached state)
  getCount: (countKey: string) => {
    return get().dhikrCounts[countKey] ?? 0;
  },

  // Set adhkar list directly (used for super category navigation)
  // categoryTitles is a map of categoryId -> short title
  setAdhkarList: (adhkar: Dhikr[], categoryTitles?: Record<string, string>) => {
    set({
      adhkarInCategory: adhkar,
      selectedCategory: null, // Clear selected category since we're using a custom list
      categoryTitlesMap: categoryTitles || {},
    });
  },

  // Get category title from the map (used for dhikr reader when paging)
  getCategoryTitle: (categoryId: string) => {
    const {categoryTitlesMap, allCategories} = get();
    // First try the custom map (from super category navigation)
    if (categoryTitlesMap[categoryId]) {
      return categoryTitlesMap[categoryId];
    }
    // Fall back to allCategories
    const category = allCategories.find(c => c.id === categoryId);
    return category?.title;
  },

  // Reset all state to initial values
  reset: () => {
    set({
      allCategories: [],
      groupedCategories: initialGroupedCategories,
      mainSuperCategories: [],
      otherSuperCategories: [],
      superCategoriesLoaded: false,
      selectedCategory: null,
      adhkarInCategory: [],
      currentDhikr: null,
      currentDhikrIndex: 0,
      savedIds: new Set<string>(),
      dhikrCounts: {},
      dhikrCountsDay: null, // @ai
      categoryTitlesMap: {},
      loading: true,
      categoriesLoaded: false,
      error: null,
      isLoading: false,
    });
  },
}));
