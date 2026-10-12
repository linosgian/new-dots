import { hashColor, HOUSEHOLD_COLORS } from '../utils/color'
import styles from './HouseholdBadge.module.css'

export function householdColor(id: number): string {
  return hashColor(String(id), HOUSEHOLD_COLORS)
}

interface HouseholdBadgeProps {
  id: number
  name: string
  size?: 'sm' | 'md'
}

export default function HouseholdBadge({ id, name, size = 'sm' }: HouseholdBadgeProps) {
  return (
    <span className={`${styles.badge} ${styles[size]}`}>
      <span className={styles.dot} style={{ background: householdColor(id) }} aria-hidden="true" />
      {name}
    </span>
  )
}
