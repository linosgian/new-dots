import { hashColor, AVATAR_COLORS } from '../utils/color'
import styles from './Avatar.module.css'

function avatarColor(username: string): string {
  return hashColor(username, AVATAR_COLORS)
}

interface AvatarProps {
  username: string
  size?: 'sm' | 'md'
}

export default function Avatar({ username, size = 'md' }: AvatarProps) {
  return (
    <span
      className={`${styles.avatar} ${styles[size]}`}
      style={{ background: avatarColor(username) }}
      aria-hidden="true"
    >
      {username[0]?.toUpperCase()}
    </span>
  )
}
