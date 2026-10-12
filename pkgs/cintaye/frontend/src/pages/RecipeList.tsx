import { useState, useCallback, useMemo } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { useOutletContext } from 'react-router-dom'
import { recipesApi } from '../api/recipes'
import { householdsApi } from '../api/households'
import RecipeCard from '../components/RecipeCard'
import HouseholdSidebar from '../components/HouseholdSidebar'
import type { Recipe, User } from '../types'
import styles from './RecipeList.module.css'

// Comma-separated household ids, shared format between the URL param and
// localStorage. `null` means "not set" (fall through to the next source);
// `''` is a deliberate, persisted choice of "all households".
const STORAGE_KEY = 'cintaye:households'

function parseIdList(raw: string | null): Set<number> | null {
  if (raw === null) return null
  if (raw === '') return new Set()
  return new Set(raw.split(',').map(Number).filter(n => !Number.isNaN(n)))
}

function encodeIdList(ids: Set<number>): string {
  return [...ids].sort((a, b) => a - b).join(',')
}

export default function RecipeList() {
  const user = useOutletContext<User | null>()

  const [search, setSearch] = useState('')
  const [activeTag, setActiveTag] = useState('')
  const [debouncedSearch, setDebouncedSearch] = useState('')

  // Logged-in users see their own household(s) by default until they pick
  // something else.
  const { data: myHouseholds } = useQuery({
    queryKey: ['households'],
    queryFn: householdsApi.mine,
    enabled: user != null,
  })

  const [searchParams, setSearchParams] = useSearchParams()
  const urlSelected = useMemo(() => parseIdList(searchParams.get('households')), [searchParams])
  const [storedSelected, setStoredSelected] = useState<Set<number> | null>(
    () => parseIdList(localStorage.getItem(STORAGE_KEY)),
  )

  const defaultSelected = useMemo(() => {
    if (user && myHouseholds && myHouseholds.length > 0) return new Set(myHouseholds.map(h => h.id))
    return new Set<number>()
  }, [user, myHouseholds])

  // Priority: an explicit link (?households=...) wins, then whatever this
  // browser last picked, then the logged-in default, then "all".
  const selectedHouseholds = urlSelected ?? storedSelected ?? defaultSelected

  const updateSelected = useCallback((next: Set<number>) => {
    const encoded = encodeIdList(next)
    localStorage.setItem(STORAGE_KEY, encoded)
    setStoredSelected(next)
    setSearchParams(prev => {
      const params = new URLSearchParams(prev)
      params.set('households', encoded)
      return params
    }, { replace: true })
  }, [setSearchParams])

  const toggleHousehold = useCallback((id: number) => {
    const next = new Set(selectedHouseholds)
    next.has(id) ? next.delete(id) : next.add(id)
    updateSelected(next)
  }, [selectedHouseholds, updateSelected])

  const selectAllHouseholds = useCallback(() => updateSelected(new Set()), [updateSelected])

  const householdIdsParam = [...selectedHouseholds].sort((a, b) => a - b)

  const { data: recipes = [], isLoading } = useQuery({
    queryKey: ['recipes', debouncedSearch, activeTag, householdIdsParam.join(',')],
    queryFn: () => recipesApi.list({ q: debouncedSearch, tag: activeTag, household_ids: householdIdsParam }),
  })

  const { data: tags = [] } = useQuery({
    queryKey: ['tags'],
    queryFn: recipesApi.tags,
  })

  const handleSearch = (val: string) => {
    setSearch(val)
    clearTimeout((handleSearch as unknown as { timer?: ReturnType<typeof setTimeout> }).timer)
    ;(handleSearch as unknown as { timer?: ReturnType<typeof setTimeout> }).timer = setTimeout(
      () => setDebouncedSearch(val),
      300,
    )
  }

  const [collapsed, setCollapsed] = useState<Set<number>>(new Set())
  const toggleSection = useCallback((id: number) => {
    setCollapsed(prev => {
      const next = new Set(prev)
      next.has(id) ? next.delete(id) : next.add(id)
      return next
    })
  }, [])

  // Flat, badge-per-card grid once you've narrowed things down (a search, a
  // tag, or exactly one household selected) — grouping headers would just
  // be noise at that point. Otherwise, group by household so browsing
  // everything isn't one undifferentiated list.
  const householdIds = [...new Set(recipes.map(r => r.household_id))]
  const flat = debouncedSearch !== '' || activeTag !== '' || selectedHouseholds.size === 1
  const grouped = !flat && householdIds.length > 1

  const sections: { id: number; name: string; recipes: Recipe[] }[] = grouped
    ? householdIds.map(id => ({
        id,
        name: recipes.find(r => r.household_id === id)?.household_name ?? `Household ${id}`,
        recipes: recipes.filter(r => r.household_id === id),
      }))
    : [{ id: 0, name: '', recipes }]

  const empty = !isLoading && recipes.length === 0

  return (
    <div className={styles.page}>
      <HouseholdSidebar
        selected={selectedHouseholds}
        onToggle={toggleHousehold}
        onSelectAll={selectAllHouseholds}
      />

      <div className={styles.content}>
        <div className={styles.header}>
          <h2 className={styles.heading}>Recipes</h2>
          <div className={styles.actions}>
            {user ? (
              <>
                <Link to="/recipes/new" className={styles.btnPrimary}>+ New recipe</Link>
                <Link to="/recipes/import" className={styles.btnOutline}>Import</Link>
              </>
            ) : (
              <Link to="/login" className={styles.btnOutline}>Sign in to add recipes</Link>
            )}
          </div>
        </div>

        <div className={styles.filters}>
          <input
            className={styles.search}
            type="search"
            placeholder="Search recipes…"
            value={search}
            onChange={e => handleSearch(e.target.value)}
          />
        </div>

        {tags.length > 0 && (
          <div className={styles.tagBar}>
            <button
              className={`${styles.tagBtn} ${activeTag === '' ? styles.tagActive : ''}`}
              onClick={() => setActiveTag('')}
            >
              All
            </button>
            {tags.map(tag => (
              <button
                key={tag}
                className={`${styles.tagBtn} ${activeTag === tag ? styles.tagActive : ''}`}
                onClick={() => setActiveTag(activeTag === tag ? '' : tag)}
              >
                {tag}
              </button>
            ))}
          </div>
        )}

        {isLoading ? (
          <p className={styles.empty}>Loading…</p>
        ) : empty ? (
          <p className={styles.empty}>
            {search || activeTag || selectedHouseholds.size > 0
              ? 'No recipes match your filters.'
              : 'No recipes yet.'}
          </p>
        ) : (
          sections.map(section => {
            const isCollapsed = collapsed.has(section.id)
            return (
              <div key={section.id} className={grouped ? styles.section : undefined}>
                {grouped && (
                  <button
                    className={styles.sectionHeading}
                    onClick={() => toggleSection(section.id)}
                    aria-expanded={!isCollapsed}
                  >
                    <span>{section.name}</span>
                    <span className={styles.sectionMeta}>
                      {section.recipes.length} recipe{section.recipes.length !== 1 ? 's' : ''}
                    </span>
                    <span className={`${styles.chevron} ${isCollapsed ? styles.chevronCollapsed : ''}`}>
                      ›
                    </span>
                  </button>
                )}
                {!isCollapsed && (
                  <div className={styles.grid}>
                    {section.recipes.map(r => <RecipeCard key={r.id} recipe={r} />)}
                  </div>
                )}
              </div>
            )
          })
        )}
      </div>
    </div>
  )
}
