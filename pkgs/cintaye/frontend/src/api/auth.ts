import { api } from './client'
import type { User } from '../types'

export const authApi = {
  register: (username: string, password: string, inviteCode?: string) =>
    api.post<User>('/api/auth/register', { username, password, invite_code: inviteCode ?? '' }),

  login: (username: string, password: string) =>
    api.post<User>('/api/auth/login', { username, password }),

  logout: () => api.post<{ ok: string }>('/api/auth/logout'),

  me: () => api.get<User | null>('/api/auth/me'),

  listUsers: () => api.get<User[]>('/api/users'),

  deleteUser: (id: number) => api.delete<{ ok: string }>(`/api/users/${id}`),
}
