import { createBrowserRouter, RouterProvider, Navigate, Outlet } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { authApi } from './api/auth'
import Login from './pages/Login'
import Register from './pages/Register'
import RecipeList from './pages/RecipeList'
import RecipeDetail from './pages/RecipeDetail'
import RecipeEdit from './pages/RecipeEdit'
import ImportRecipe from './pages/ImportRecipe'
import HouseholdSettings from './pages/HouseholdSettings'
import Nav from './components/Nav'

// Browsing/searching recipes never requires a login — only Layout's Nav and
// the two public pages below depend on the user's identity, and only to
// personalize (e.g. show/hide "New recipe"). RequireAuth is the boundary
// for pages that actually mutate data.
function Layout() {
  const { data: user, isLoading } = useQuery({
    queryKey: ['me'],
    queryFn: authApi.me,
    retry: false,
  })

  return (
    <>
      <Nav user={user ?? null} />
      <main style={{ maxWidth: 1320, margin: '0 auto', padding: '1.5rem 1rem' }}>
        {isLoading ? <p>Loading…</p> : <Outlet context={user ?? null} />}
      </main>
    </>
  )
}

function RequireAuth() {
  // Same query key as Layout's — react-query dedups this against the cache
  // instead of firing a second request.
  const { data: user, isLoading } = useQuery({
    queryKey: ['me'],
    queryFn: authApi.me,
    retry: false,
  })

  if (isLoading) return <p>Loading…</p>
  if (!user) return <Navigate to="/login" replace />

  return <Outlet context={user} />
}

const router = createBrowserRouter([
  { path: '/login', element: <Login /> },
  { path: '/register', element: <Register /> },
  {
    element: <Layout />,
    children: [
      { path: '/', element: <RecipeList /> },
      { path: '/recipes/:id', element: <RecipeDetail /> },
      {
        element: <RequireAuth />,
        children: [
          { path: '/recipes/new', element: <RecipeEdit /> },
          { path: '/recipes/import', element: <ImportRecipe /> },
          { path: '/recipes/:id/edit', element: <RecipeEdit /> },
          { path: '/household', element: <HouseholdSettings /> },
        ],
      },
    ],
  },
])

export default function App() {
  return <RouterProvider router={router} />
}
