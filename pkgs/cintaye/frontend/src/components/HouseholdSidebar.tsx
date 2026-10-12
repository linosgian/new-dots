import { useQuery } from '@tanstack/react-query'
import { householdsApi } from '../api/households'
import { householdColor } from './HouseholdBadge'
import styles from './HouseholdSidebar.module.css'

interface HouseholdSidebarProps {
  selected: Set<number>
  onToggle: (id: number) => void
  onSelectAll: () => void
}

export default function HouseholdSidebar({ selected, onToggle, onSelectAll }: HouseholdSidebarProps) {
  const { data: households = [] } = useQuery({
    queryKey: ['households-public'],
    queryFn: householdsApi.list,
  })

  if (households.length === 0) return null

  const totalRecipes = households.reduce((sum, h) => sum + (h.recipe_count ?? 0), 0)

  return (
    <nav className={styles.sidebar} aria-label="Filter by household">
      <button
        type="button"
        className={`${styles.row} ${selected.size === 0 ? styles.active : ''}`}
        onClick={onSelectAll}
      >
        <span className={styles.dot} style={{ background: 'var(--color-text-muted)' }} aria-hidden="true" />
        <span className={styles.name}>All households</span>
        <span className={styles.count}>{totalRecipes}</span>
      </button>
      {households.map(h => (
        <button
          key={h.id}
          type="button"
          className={`${styles.row} ${selected.has(h.id) ? styles.active : ''}`}
          onClick={() => onToggle(h.id)}
          aria-pressed={selected.has(h.id)}
        >
          <span className={styles.dot} style={{ background: householdColor(h.id) }} aria-hidden="true" />
          <span className={styles.name}>{h.name}</span>
          <span className={styles.count}>{h.recipe_count ?? 0}</span>
        </button>
      ))}
    </nav>
  )
}
