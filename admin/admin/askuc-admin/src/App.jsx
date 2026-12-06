import { useEffect, useRef, useState } from 'react';
import campusGraph from '@askuc-assets/campus_graph.json';
import placeInfoDefaults from '@askuc-assets/place_info/place_info.json';
import floor1Plan from '@askuc-assets/floorplans/Main_1_Floor_transparent.png';
import mezzaninePlan from '@askuc-assets/floorplans/Mezzanine_Floor_transparent.png';
import floor2Plan from '@askuc-assets/floorplans/Main_2_Floor_transparent.png';
import floor3Plan from '@askuc-assets/floorplans/Main_3_Floor_transparent.png';
import floor4Plan from '@askuc-assets/floorplans/Main_4ft_Floor_transparent.png';
import floor5Plan from '@askuc-assets/floorplans/Main_5ft_Floor_CSS.png';
import floor6Plan from '@askuc-assets/floorplans/Main_6F_Floor.png';
import floor7Plan from '@askuc-assets/floorplans/Main_7ft_Floor.png';
import {
  findUnconnected,
  groupStairwells,
  isDoor,
  isStop,
  listDoors,
} from './campusMap';
import {
  adminSignIn,
  adminSignOut,
  auth,
  checkForAdminAccount,
  closeMapStops,
  hidePlace,
  MAX_PLACE_IMAGE_LENGTH,
  MAX_PLACE_PICTURES,
  removePlaceImage,
  resetPlaceInfo,
  resetPlaceName,
  restorePlace,
  savePlaceImage,
  savePlaceInfo,
  savePlaceName,
  subscribeToPlaceImages,
  subscribeToPlaceInfo,
  subscribeToPlaceNames,
  subscribeToHiddenPlaces,
  createBlockedWord,
  createAdminAccount,
  createAdminStaffAccount,
  createAnnouncement,
  announcementTypes,
  createFaq,
  createStudentAccount,
  removeAdminStaffAccount,
  deleteAnnouncement,
  deleteBlockedWord,
  deleteFaq,
  deleteStudentAccount,
  getAnnouncements,
  getCurrentAdminProfile,
  getFaqs,
  getStudents,
  isAdminUser,
  reopenMapStops,
  resetStudentPassword,
  subscribeToAdminAuthState,
  subscribeToAdminStaff,
  subscribeToCurrentAdminProfile,
  subscribeToBlockedWords,
  subscribeToAnnouncementCount,
  subscribeToAnnouncements,
  subscribeToChatbotQueries,
  subscribeToFeedback,
  subscribeToFaqCount,
  subscribeToMapClosures,
  subscribeToNavigationSearches,
  subscribeToUserCount,
  subscribeToGuestCount,
  userTypeLabels,
  updateAnnouncement,
  updateCurrentAdminName,
  updateFaq,
  updateStudentAccount,
} from './firebase';

const adminRememberKey = 'askuc_admin_remember_me';
const adminEmailKey = 'askuc_admin_email';
// Older versions saved the admin password here; it is now only removed.
const legacyAdminPasswordKey = 'askuc_admin_password';

function App() {
  // null until checked, so the registration link doesn't flash on load.
  const [hasAdminAccount, setHasAdminAccount] = useState(null);
  const [authMode, setAuthMode] = useState('login');
  const [loggedIn, setLoggedIn] = useState(false);
  const [adminProfile, setAdminProfile] = useState({
    firstName: 'Admin',
    lastName: 'User',
    photoUrl: '',
  });

  const [activePage, setActivePage] = useState('Dashboard');
  const [adminUid, setAdminUid] = useState(() => auth.currentUser?.uid ?? null);
  const [authReady, setAuthReady] = useState(false);

  const loadAdminProfile = async () => {
    try {
      const profile = await getCurrentAdminProfile();
      setAdminProfile(profile);
    } catch (error) {
      console.error('Failed to load admin profile:', error);
    }
  };

  useEffect(() => {
    async function loadAdminStatus() {
      try {
        const adminExists = await checkForAdminAccount();
        setHasAdminAccount(adminExists);
      } catch (error) {
        console.error('Could not check admin account status:', error);
        setHasAdminAccount(false);
      }
    }

    loadAdminStatus();
  }, []);

  useEffect(() => {
    localStorage.removeItem(legacyAdminPasswordKey);

    // "Remember me" is handled by Firebase: adminSignIn keeps the session in
    // browser storage only when it is checked, so a refresh restores it here.
    return subscribeToAdminAuthState(async (user) => {
      setAdminUid(user?.uid ?? null);

      if (!user) {
        setLoggedIn(false);
        setAuthReady(true);
        return;
      }

      const isAdmin = await isAdminUser(user.uid).catch((error) => {
        console.error('Could not verify admin access:', error);
        return false;
      });

      // Ignore a check that finished after a sign-out or account switch.
      if (auth.currentUser?.uid !== user.uid) {
        return;
      }

      setLoggedIn(isAdmin);
      setAuthReady(true);

      if (isAdmin) {
        loadAdminProfile();
      }
    });
  }, []);

  useEffect(() => {
    if (!loggedIn || !adminUid) {
      return undefined;
    }

    return subscribeToCurrentAdminProfile(
      (profile) => {
        if (profile.role !== 'admin') {
          setLoggedIn(false);
          setAuthMode('login');
          setActivePage('Dashboard');
          adminSignOut(auth).catch((error) => {
            console.error('Failed to sign out a removed admin:', error);
          });
          return;
        }
        setAdminProfile(profile);
      },
      (error) => console.error('Failed to keep admin profile in sync:', error),
    );
  }, [loggedIn, adminUid]);

  const handleLogin = async () => {
    setLoggedIn(true);
    await loadAdminProfile();
  };

  const handleLogout = async () => {
    try {
      await adminSignOut(auth);
    } catch (error) {
      console.warn('Firebase sign-out warning:', error);
    }

    setAuthMode('login');
    setLoggedIn(false);
    setActivePage('Dashboard');
  };

  if (!authReady) {
    return null;
  }

  if (!loggedIn) {
    return (
      <AuthScreen
        mode={authMode}
        setMode={setAuthMode}
        canRegister={hasAdminAccount === false}
        onCreated={() => {
          setHasAdminAccount(true);
          setAuthMode('login');
        }}
        onLogin={handleLogin}
      />
    );
  }

  return (
    <AdminLayout
      activePage={activePage}
      setActivePage={setActivePage}
      onLogout={handleLogout}
      adminProfile={adminProfile}
      onProfileUpdated={setAdminProfile}
    />
  );
}

function AuthScreen({ mode, setMode, canRegister, onCreated, onLogin }) {
  if (mode === 'register' && canRegister) {
    return <CreateAdminAccount onCreated={onCreated} onSwitchToLogin={() => setMode('login')} />;
  }

  return (
    <AdminLogin
      onLogin={onLogin}
      onSwitchToRegister={canRegister ? () => setMode('register') : null}
    />
  );
}

function CreateAdminAccount({ onCreated, onSwitchToLogin }) {
  const [firstName, setFirstName] = useState('');
  const [lastName, setLastName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);

  const handleSubmit = async (event) => {
    event.preventDefault();

    if (!firstName.trim() || !lastName.trim() || !email.trim() || !password) {
      alert('Please complete all registration fields.');
      return;
    }

    if (password.length < 6) {
      alert('Password must be at least 6 characters long.');
      return;
    }

    if (password !== confirmPassword) {
      alert('Passwords do not match.');
      return;
    }

    try {
      setIsSubmitting(true);
      await createAdminAccount({ firstName, lastName, email, password });
      alert('Admin account created successfully. Please sign in.');
      onCreated();
    } catch (error) {
      alert(error.message || 'Failed to create admin account.');
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="login-page">
      <div className="login-card">
        <button
          type="button"
          className="registration-close-button"
          onClick={onSwitchToLogin}
          aria-label="Back to login"
          title="Back to login"
        >
          ×
        </button>
        <div className="admin-logo">
          <div className="admin-logo-icon">▦</div>
          <h1>Create Admin</h1>
          <p>Set up the first admin account</p>
        </div>

        <form onSubmit={handleSubmit}>
          <div className="form-group">
            <label>First Name</label>
            <input
              type="text"
              placeholder="Enter first name"
              value={firstName}
              onChange={(event) => setFirstName(event.target.value)}
              required
            />
          </div>

          <div className="form-group">
            <label>Last Name</label>
            <input
              type="text"
              placeholder="Enter last name"
              value={lastName}
              onChange={(event) => setLastName(event.target.value)}
              required
            />
          </div>

          <div className="form-group">
            <label>Admin Email</label>
            <input
              type="email"
              placeholder="admin@university.edu"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              required
            />
          </div>

          <div className="form-group">
            <label>Password</label>
            <input
              type="password"
              placeholder="Enter password"
              value={password}
              onChange={(event) => setPassword(event.target.value)}
              required
            />
          </div>

          <div className="form-group">
            <label>Confirm Password</label>
            <input
              type="password"
              placeholder="Confirm password"
              value={confirmPassword}
              onChange={(event) => setConfirmPassword(event.target.value)}
              required
            />
          </div>

          <button type="submit" className="login-button" disabled={isSubmitting}>
            {isSubmitting ? 'Creating...' : 'Create Admin Account'}
          </button>

          <div className="login-footer" style={{ marginTop: 18 }}>
            <button
              type="button"
              className="forgot-button"
              onClick={onSwitchToLogin}
              style={{ color: '#0866E8', background: 'transparent', border: 'none', cursor: 'pointer' }}
            >
              Already have an account? Login
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}

/* ============================================================
   ADMIN LOGIN
============================================================ */

function AdminLogin({ onLogin, onSwitchToRegister }) {
  const [email, setEmail] = useState(() => localStorage.getItem(adminEmailKey) ?? '');
  const [password, setPassword] = useState('');
  const [remember, setRemember] = useState(() => {
    return localStorage.getItem(adminRememberKey) === 'true';
  });

  const handleLogin = async (event) => {
    event.preventDefault();

    // Only the email is saved to pre-fill the form. The session itself is
    // kept by Firebase, never by storing the password.
    if (remember) {
      localStorage.setItem(adminRememberKey, 'true');
      localStorage.setItem(adminEmailKey, email);
    } else {
      localStorage.removeItem(adminRememberKey);
      localStorage.removeItem(adminEmailKey);
    }

    try {
      const user = await adminSignIn(email, password, remember);

      if (user) {
        onLogin();
      }
    } catch (error) {
      alert(error.message || 'Admin login failed.');
    }
  };

  return (
    <div className="login-page">
      <div className="login-card">

        <div className="admin-logo">
          <div className="admin-logo-icon">▦</div>
          <h1>Campus Admin</h1>
          <p>University Portal</p>
        </div>

        <form onSubmit={handleLogin}>

          <div className="form-group">
            <label>Admin Email</label>

            <input
              type="email"
              placeholder="admin@university.edu"
              value={email}
              autoComplete="username"
              onChange={(event) => setEmail(event.target.value)}
              required
            />
          </div>

          <div className="form-group">
            <label>Password</label>

            <input
              type="password"
              placeholder="Enter password"
              value={password}
              autoComplete="current-password"
              onChange={(event) => setPassword(event.target.value)}
              required
            />
          </div>

          <div className="login-options">

            <label className="remember">
              <input
                type="checkbox"
                checked={remember}
                onChange={(event) => setRemember(event.target.checked)}
              />

              <span>Remember me</span>
            </label>

            <button
              type="button"
              className="forgot-button"
            >
              Forgot Password?
            </button>

          </div>

          <button
            type="submit"
            className="login-button"
          >
            Sign In
          </button>

        </form>

        <div className="login-footer">
          University Campus Administration System
        </div>

        {onSwitchToRegister && (
          <div className="login-footer" style={{ marginTop: 12 }}>
            <button
              type="button"
              className="forgot-button"
              onClick={onSwitchToRegister}
              style={{ color: '#0866E8', background: 'transparent', border: 'none', cursor: 'pointer' }}
            >
              Create admin account
            </button>
          </div>
        )}

      </div>
    </div>
  );
}

/* ============================================================
   ADMIN LAYOUT
============================================================ */

function AdminLayout({
  activePage,
  setActivePage,
  onLogout,
  adminProfile,
  onProfileUpdated,
}) {
  return (
    <div className="admin-layout">

      <Sidebar
        activePage={activePage}
        setActivePage={setActivePage}
        onLogout={onLogout}
        adminProfile={adminProfile}
      />

      <main className="main-area">

        <Topbar activePage={activePage} adminProfile={adminProfile} />

        <div className="page-content">

          {activePage === 'Dashboard' && <Dashboard setActivePage={setActivePage} />}

          {activePage === 'Content' && <ContentPage />}

          {activePage === 'Inquiries' && <InquiriesPage />}

          {activePage === 'Users' && <UsersPage />}

          {activePage === 'Admin Staff' && <AdminStaffPage />}

          {activePage === 'Announcements' && (
            <AnnouncementsPage />
          )}

          {activePage === 'Map' && <MapPage />}

          {activePage === 'Feedback' && <FeedbackPage />}

          {activePage === 'Profile Settings' && (
            <ProfileSettingsPage
              adminProfile={adminProfile}
              onProfileUpdated={onProfileUpdated}
            />
          )}

        </div>

      </main>

    </div>
  );
}

/* ============================================================
   SIDEBAR
============================================================ */

function Sidebar({
  activePage,
  setActivePage,
  onLogout,
  adminProfile,
}) {
  const menuItems = [
    {
      name: 'Dashboard',
      icon: '▣',
    },
    {
      name: 'Content',
      icon: '▤',
    },
    {
      name: 'Inquiries',
      icon: '✉',
    },
    {
      name: 'Users',
      icon: '♙',
    },
    {
      name: 'Admin Staff',
      icon: '♟',
    },
    {
      name: 'Announcements',
      icon: '⚑',
    },
    {
      name: 'Map',
      icon: '⌖',
    },
    {
      name: 'Feedback',
      icon: '★',
    },
    {
      name: 'Profile Settings',
      icon: '⚙',
    },
  ];

  return (
    <aside className="sidebar">

      <div className="sidebar-header">

        <div className="sidebar-logo">
          ▦
        </div>

        <div>
          <div className="sidebar-title">
            AskUC Admin
          </div>

          <div className="sidebar-subtitle">
            University Portal
          </div>
        </div>

      </div>

      <nav className="sidebar-menu">

        {menuItems.map((item) => (
          <button
            key={item.name}
            className={`menu-item ${
              activePage === item.name
                ? 'active'
                : ''
            }`}
            onClick={() => setActivePage(item.name)}
          >

            <span className="menu-icon">
              {item.icon}
            </span>

            <span>{item.name}</span>

          </button>
        ))}

      </nav>

      <div className="sidebar-bottom">

        <div className="admin-profile">

          <div className="profile-avatar">
            {adminProfile.photoUrl ? (
              <img src={adminProfile.photoUrl} alt="Admin avatar" className="profile-image" />
            ) : (
              `${(adminProfile.firstName || 'A').charAt(0)}${(adminProfile.lastName || 'U').charAt(0)}`.toUpperCase()
            )}
          </div>

          <div className="profile-info">

            <strong>
              {`${adminProfile.firstName || 'Admin'} ${adminProfile.lastName || 'User'}`.trim()}
            </strong>

            <span>
              Administrator
            </span>

          </div>

        </div>

        <button
          className="logout-button"
          onClick={onLogout}
        >
          <span>↪</span>
          Logout
        </button>

      </div>

    </aside>
  );
}

/* ============================================================
   TOPBAR
============================================================ */

function Topbar({ activePage, adminProfile }) {
  return (
    <header className="topbar">

      <div>
        <h2>{activePage}</h2>

        <p>
          AskUC Administration Portal
        </p>
      </div>

      <div className="topbar-admin">

        <div className="topbar-avatar">
          {adminProfile.photoUrl ? (
            <img src={adminProfile.photoUrl} alt="Admin avatar" className="profile-image" />
          ) : (
            `${(adminProfile.firstName || 'A').charAt(0)}${(adminProfile.lastName || 'U').charAt(0)}`.toUpperCase()
          )}
        </div>

        <div>
          <strong>{`${adminProfile.firstName || 'Admin'} ${adminProfile.lastName || 'User'}`.trim()}</strong>
          <span>Administrator</span>
        </div>

      </div>

    </header>
  );
}

/* ============================================================
   DASHBOARD
============================================================ */

function ProfileSettingsPage({ adminProfile, onProfileUpdated }) {
  const [firstName, setFirstName] = useState(adminProfile.firstName || '');
  const [lastName, setLastName] = useState(adminProfile.lastName || '');
  const [isEditing, setIsEditing] = useState(false);
  const [isSaving, setIsSaving] = useState(false);

  useEffect(() => {
    setFirstName(adminProfile.firstName || '');
    setLastName(adminProfile.lastName || '');
  }, [adminProfile.firstName, adminProfile.lastName]);

  const fullName = `${adminProfile.firstName || 'Admin'} ${adminProfile.lastName || 'User'}`.trim();
  const initials = `${(adminProfile.firstName || 'A').charAt(0)}${(adminProfile.lastName || 'U').charAt(0)}`.toUpperCase();
  const email = adminProfile.email || auth.currentUser?.email || 'Not available';
  const fields = [
    { label: 'First name', value: adminProfile.firstName || 'Not available' },
    { label: 'Last name', value: adminProfile.lastName || 'Not available' },
    { label: 'Admin ID', value: adminProfile.studentId || 'ADMIN' },
    { label: 'Email address', value: email },
    { label: 'Role', value: adminProfile.role || 'admin' },
  ];

  const handleSaveName = async (event) => {
    event.preventDefault();

    if (!firstName.trim() || !lastName.trim()) {
      alert('Please enter both a first name and last name.');
      return;
    }

    try {
      setIsSaving(true);
      await updateCurrentAdminName({ firstName, lastName });
      onProfileUpdated({
        ...adminProfile,
        firstName: firstName.trim(),
        lastName: lastName.trim(),
      });
      setIsEditing(false);
      alert('Admin name updated successfully.');
    } catch (error) {
      alert(error.message || 'Failed to update the admin name.');
    } finally {
      setIsSaving(false);
    }
  };

  const handleCancelEdit = () => {
    setFirstName(adminProfile.firstName || '');
    setLastName(adminProfile.lastName || '');
    setIsEditing(false);
  };

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Profile Settings</h1>
          <p>Your administrator details from the AskUC database.</p>
        </div>
      </div>

      <section className="profile-settings-card">
        <div className="profile-settings-summary">
          <div className="profile-settings-avatar">
            {adminProfile.photoUrl ? (
              <img src={adminProfile.photoUrl} alt="Admin avatar" className="profile-image" />
            ) : (
              initials
            )}
          </div>
          <div>
            <h3>{fullName}</h3>
            <p>{email}</p>
          </div>
          <span className="profile-live-status">Live from database</span>
        </div>

        <div className="profile-details-grid">
          {fields.map((field) => (
            <div className="profile-detail" key={field.label}>
              <span>{field.label}</span>
              <strong>{field.value}</strong>
            </div>
          ))}
        </div>

        {isEditing ? (
          <form className="profile-name-form" onSubmit={handleSaveName}>
            <div>
              <h3>Edit name</h3>
              <p>This updates the name in your administrator database record.</p>
            </div>

            <div className="profile-name-fields">
              <label>
                First name
                <input
                  type="text"
                  value={firstName}
                  onChange={(event) => setFirstName(event.target.value)}
                  disabled={isSaving}
                  required
                />
              </label>

              <label>
                Last name
                <input
                  type="text"
                  value={lastName}
                  onChange={(event) => setLastName(event.target.value)}
                  disabled={isSaving}
                  required
                />
              </label>
            </div>

            <div className="profile-name-actions">
              <button type="submit" className="primary-button" disabled={isSaving}>
                {isSaving ? 'Saving...' : 'Save name'}
              </button>
              <button type="button" className="secondary-button" onClick={handleCancelEdit} disabled={isSaving}>
                Cancel
              </button>
            </div>
          </form>
        ) : (
          <div className="profile-edit-row">
            <div>
              <h3>Admin name</h3>
              <p>Change the name shown on your administrator profile.</p>
            </div>
            <button type="button" className="primary-button" onClick={() => setIsEditing(true)}>
              Edit name
            </button>
          </div>
        )}
      </section>
    </div>
  );
}

function Dashboard({ setActivePage }) {
  const [userCount, setUserCount] = useState({ total: 0, students: 0, admins: 0 });
  // null until loaded, or when the guests list can't be read.
  const [guestCount, setGuestCount] = useState(null);
  const [announcementCount, setAnnouncementCount] = useState(0);
  const [faqCount, setFaqCount] = useState(0);
  const [chatbotQueries, setChatbotQueries] = useState([]);
  const [navigationSearches, setNavigationSearches] = useState([]);
  const [loadingUsers, setLoadingUsers] = useState(true);
  const [loadingAnnouncements, setLoadingAnnouncements] = useState(true);
  const [loadingFaqs, setLoadingFaqs] = useState(true);
  const [loadingChatbotQueries, setLoadingChatbotQueries] = useState(true);

  useEffect(() => {
    const unsubscribe = subscribeToUserCount(
      (counts) => {
        setUserCount(counts);
        setLoadingUsers(false);
      },
      (error) => {
        console.error('Failed to load user count:', error);
        setUserCount({ total: 0, students: 0, admins: 0 });
        setLoadingUsers(false);
      },
    );

    return () => unsubscribe && unsubscribe();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToGuestCount(
      (count) => setGuestCount(count),
      (error) => {
        console.error('Failed to load guest count:', error);
        setGuestCount(null);
      },
    );

    return () => unsubscribe && unsubscribe();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToAnnouncementCount((count) => {
      setAnnouncementCount(count);
      setLoadingAnnouncements(false);
    });

    return () => unsubscribe && unsubscribe();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToFaqCount((count) => {
      setFaqCount(count);
      setLoadingFaqs(false);
    });

    return () => unsubscribe && unsubscribe();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToChatbotQueries(
      (queries) => {
        setChatbotQueries(queries);
        setLoadingChatbotQueries(false);
      },
      (error) => {
        console.error('Failed to load chatbot queries:', error);
        setChatbotQueries([]);
        setLoadingChatbotQueries(false);
      },
    );

    return () => unsubscribe && unsubscribe();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToNavigationSearches(
      (searches) => setNavigationSearches(searches),
      (error) => {
        console.error('Failed to load navigation searches:', error);
        setNavigationSearches([]);
      },
    );

    return () => unsubscribe && unsubscribe();
  }, []);

  return (
    <div className="dashboard">

      <div className="page-heading">

        <div>
          <h1>Dashboard</h1>

          <p>
            Overview of the AskUC campus assistance system.
          </p>
        </div>

      </div>

      {/* STATISTICS */}

      <div className="stats-grid">

        <StatCard
          icon="♙"
          title="Users"
          value={loadingUsers ? 'Loading...' : String(userCount.total)}
          change="Live"
          description={
            loadingUsers
              ? 'Total user accounts'
              : `${userCount.students} ${userCount.students === 1 ? 'student' : 'students'}, `
                + `${userCount.admins} ${userCount.admins === 1 ? 'admin' : 'admins'}`
                + (guestCount === null
                  ? ''
                  : ` · ${guestCount} guest ${guestCount === 1 ? 'visit' : 'visits'}`)
          }
        />

        <StatCard
          icon="▤"
          title="Chatbot Queries"
          value={loadingChatbotQueries ? 'Loading...' : String(chatbotQueries.length)}
          change="Live"
          description="Total student inquiries"
        />

        <StatCard
          icon="?"
          title="Campus FAQs"
          value={loadingFaqs ? 'Loading...' : String(faqCount)}
          change="Live"
          description="Knowledge base entries"
        />

        <StatCard
          icon="⚑"
          title="Announcements"
          value={loadingAnnouncements ? 'Loading...' : String(announcementCount)}
          change="Live"
          description="Published announcements"
        />

      </div>

      {/* CHARTS */}

      <div className="charts-grid">

        <ChartCard
          title="Chatbot Queries"
          subtitle="Live student questions over the past week"
        >
          <BarChart queries={chatbotQueries} />
        </ChartCard>

        <ChartCard
          title="Navigation Searches"
          subtitle="Live campus route searches over the past week"
        >
          <LineChart searches={navigationSearches} />
        </ChartCard>

      </div>

      {/* TABLES */}

      <div className="bottom-grid">

        <RecentAnnouncements setActivePage={setActivePage} />

        <MostSearchedLocations />

      </div>

    </div>
  );
}

/* ============================================================
   STAT CARD
============================================================ */

function StatCard({
  icon,
  title,
  value,
  change,
  description,
}) {
  return (
    <div className="stat-card">

      <div className="stat-top">

        <div className="stat-icon">
          {icon}
        </div>

        <span className="stat-change">
          {change}
        </span>

      </div>

      <div className="stat-value">
        {value}
      </div>

      <div className="stat-title">
        {title}
      </div>

      <div className="stat-description">
        {description}
      </div>

    </div>
  );
}

/* ============================================================
   CHART CARD
============================================================ */

function ChartCard({
  title,
  subtitle,
  children,
}) {
  return (
    <div className="chart-card">

      <div className="chart-header">

        <div>
          <h3>{title}</h3>

          <p>{subtitle}</p>
        </div>

      </div>

      {children}

    </div>
  );
}

/* ============================================================
   BAR CHART
============================================================ */

function BarChart({ queries }) {
  const today = new Date();
  const days = Array.from({ length: 7 }, (_, index) => {
    const date = new Date(today);
    date.setHours(0, 0, 0, 0);
    date.setDate(today.getDate() - (6 - index));
    return date;
  });
  const values = days.map((day) => {
    const nextDay = new Date(day);
    nextDay.setDate(day.getDate() + 1);

    return queries.filter((item) => {
      const createdAt = item.createdAt?.toDate?.();
      return createdAt && createdAt >= day && createdAt < nextDay;
    }).length;
  });
  const largestValue = Math.max(...values, 1);

  return (
    <div className="bar-chart">

      {values.map((value, index) => (
        <div
          className="bar-wrapper"
          key={index}
        >

          <div
            className="bar"
            style={{
              height: value === 0 ? '0%' : `${Math.max((value / largestValue) * 100, 5)}%`,
            }}
          />

          <span>
            {days[index].toLocaleDateString('en-US', { weekday: 'narrow' })}
          </span>

        </div>
      ))}

    </div>
  );
}

/* ============================================================
   LINE CHART
============================================================ */

function LineChart({ searches }) {
  const today = new Date();
  const days = Array.from({ length: 7 }, (_, index) => {
    const date = new Date(today);
    date.setHours(0, 0, 0, 0);
    date.setDate(today.getDate() - (6 - index));
    return date;
  });
  const values = days.map((day) => {
    const nextDay = new Date(day);
    nextDay.setDate(day.getDate() + 1);

    return searches.filter((item) => {
      const createdAt = item.createdAt?.toDate?.();
      return createdAt && createdAt >= day && createdAt < nextDay;
    }).length;
  });
  const largestValue = Math.max(...values, 1);
  const points = values
    .map((value, index) => {
      const x = (index / (values.length - 1)) * 500;
      const y = 150 - (value / largestValue) * 110;
      return `${x},${y}`;
    })
    .join(' ');

  return (
    <div className="line-chart">

      <svg
        viewBox="0 0 500 180"
        preserveAspectRatio="none"
      >

        <line
          x1="0"
          y1="150"
          x2="500"
          y2="150"
          className="chart-line-grid"
        />

        <line
          x1="0"
          y1="100"
          x2="500"
          y2="100"
          className="chart-line-grid"
        />

        <line
          x1="0"
          y1="50"
          x2="500"
          y2="50"
          className="chart-line-grid"
        />

        <polyline
          points={points}
          fill="none"
          className="chart-line"
        />

      </svg>

    </div>
  );
}

/* ============================================================
   RECENT QUESTIONS
============================================================ */

function RecentAnnouncements({ setActivePage }) {
  const [announcements, setAnnouncements] = useState([]);

  useEffect(() => {
    const unsubscribe = subscribeToAnnouncements((items) => {
      setAnnouncements(items.slice(0, 5));
    });

    return () => unsubscribe && unsubscribe();
  }, []);

  return (
    <div className="table-card">

      <div className="table-header">
        <h3>Latest Announcements</h3>

        <button type="button" onClick={() => setActivePage && setActivePage('Announcements')}>
          See all
        </button>
      </div>

      <div className="announcement-stack">

        {announcements.length === 0 ? (
          <div className="announcement-stack-item">
            <span>No announcements yet.</span>
          </div>
        ) : (
          announcements.map((announcement, index) => (
            <div className="announcement-stack-item" key={announcement.id || index}>
              <div className="question-number">{index + 1}</div>
              <div className="announcement-mini-copy">
                <strong>{announcement.title}</strong>
                <span>{announcement.message}</span>
              </div>
            </div>
          ))
        )}

      </div>

    </div>
  );
}

/* ============================================================
   LOCATIONS
============================================================ */

function MostSearchedLocations() {
  const locations = [
    'Registrar Office',
    'Library',
    'Accounting Office',
    'Student Affairs',
  ];

  return (
    <div className="table-card">

      <div className="table-header">

        <h3>Most Searched Locations</h3>

        <button>
          View All
        </button>

      </div>

      <div className="question-list">

        {locations.map((location, index) => (
          <div
            className="question-row"
            key={index}
          >

            <div className="question-number">
              {index + 1}
            </div>

            <span>{location}</span>

          </div>
        ))}

      </div>

    </div>
  );
}

/* ============================================================
   CONTENT PAGE
============================================================ */

function ContentPage() {
  const [question, setQuestion] = useState('');
  const [answer, setAnswer] = useState('');
  const [faqs, setFaqs] = useState([]);
  const [blockedWord, setBlockedWord] = useState('');
  const [blockedWordLanguage, setBlockedWordLanguage] = useState('English');
  const [blockedWords, setBlockedWords] = useState([]);
  const [loadingFaqs, setLoadingFaqs] = useState(true);
  const [loadingBlockedWords, setLoadingBlockedWords] = useState(true);
  const [submitting, setSubmitting] = useState(false);
  const [submittingBlockedWord, setSubmittingBlockedWord] = useState(false);
  const [editingFaqId, setEditingFaqId] = useState(null);
  const [blockedWordsError, setBlockedWordsError] = useState('');
  const faqListRef = useRef(null);
  const blockedWordListRef = useRef(null);

  async function loadFaqs() {
    try {
      const data = await getFaqs();
      setFaqs(data);
    } catch (error) {
      console.error('Failed to load FAQs:', error);
      setFaqs([]);
    } finally {
      setLoadingFaqs(false);
    }
  }

  useEffect(() => {
    loadFaqs();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToBlockedWords(
      (items) => {
        setBlockedWords(items);
        setLoadingBlockedWords(false);
        setBlockedWordsError('');
      },
      (error) => {
        console.error('Failed to load blocked words:', error);
        setBlockedWordsError('Could not load the blocked-word list. Check your connection and Firestore permissions.');
        setLoadingBlockedWords(false);
      },
    );

    return () => unsubscribe();
  }, []);

  const handleSubmit = async (event) => {
    event.preventDefault();

    if (!question.trim() || !answer.trim()) {
      alert('Please enter both the FAQ question and answer.');
      return;
    }

    try {
      setSubmitting(true);

      if (editingFaqId) {
        await updateFaq(editingFaqId, { question, answer });
        alert('FAQ updated successfully.');
      } else {
        await createFaq({ question, answer });
        alert('FAQ added successfully.');
      }

      setQuestion('');
      setAnswer('');
      setEditingFaqId(null);
      await loadFaqs();

      // New FAQs are listed first, so scroll the list back to the top to show
      // the one just added.
      if (!editingFaqId) {
        faqListRef.current?.scrollTo({ top: 0, behavior: 'smooth' });
      }
    } catch (error) {
      alert(error.message || 'Failed to save FAQ.');
    } finally {
      setSubmitting(false);
    }
  };

  const startEditFaq = (faq) => {
    setQuestion(faq.question || '');
    setAnswer(faq.answer || '');
    setEditingFaqId(faq.id);
  };

  const resetFaqForm = () => {
    setQuestion('');
    setAnswer('');
    setEditingFaqId(null);
  };

  const handleDeleteFaq = async (faqId) => {
    const confirmed = window.confirm('Delete this FAQ?');

    if (!confirmed) {
      return;
    }

    try {
      await deleteFaq(faqId);
      await loadFaqs();
    } catch (error) {
      alert(error.message || 'Failed to delete FAQ.');
    }
  };

  const handleAddBlockedWord = async (event) => {
    event.preventDefault();
    setBlockedWordsError('');

    if (!blockedWord.trim()) {
      setBlockedWordsError('Enter a word or phrase to block.');
      return;
    }

    try {
      setSubmittingBlockedWord(true);
      await createBlockedWord({
        word: blockedWord,
        language: blockedWordLanguage,
      });
      setBlockedWord('');

      // New words are listed first, so scroll the list back to the top to
      // show the one just added.
      blockedWordListRef.current?.scrollTo({ top: 0, behavior: 'smooth' });
    } catch (error) {
      console.error('Failed to add blocked word:', error);
      setBlockedWordsError(error.message || 'Could not add the blocked word.');
    } finally {
      setSubmittingBlockedWord(false);
    }
  };

  const handleDeleteBlockedWord = async (item) => {
    if (!window.confirm(`Remove "${item.word}" from the blocked list?`)) {
      return;
    }

    try {
      await deleteBlockedWord(item.id);
    } catch (error) {
      console.error('Failed to remove blocked word:', error);
      setBlockedWordsError(error.message || 'Could not remove the blocked word.');
    }
  };

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Content Management</h1>
          <p>Manage campus FAQs and the answers available to the mobile chatbot.</p>
        </div>
      </div>

      <div className="announcement-layout">
        <div className="announcement-form-card">
          <div className="announcement-card-header">
            <div className="announcement-icon">?</div>
            <div>
              <h3>{editingFaqId ? 'Edit FAQ' : 'Add FAQ'}</h3>
              <p>
                {editingFaqId
                  ? 'Update this FAQ and its chatbot answer.'
                  : 'Add a question and answer for students and the mobile chatbot.'}
              </p>
            </div>
          </div>

          <form onSubmit={handleSubmit} className="announcement-form">
            <div className="form-group">
              <label>Question</label>
              <input
                type="text"
                value={question}
                onChange={(event) => setQuestion(event.target.value)}
                placeholder="Where is the registrar office?"
                required
              />
            </div>

            <div className="form-group">
              <label>Answer</label>
              <textarea
                value={answer}
                onChange={(event) => setAnswer(event.target.value)}
                placeholder="The registrar office is located at the main administration building..."
                rows="5"
                required
              />
            </div>

            <div className="announcement-action-row">
              <button type="submit" className="login-button" disabled={submitting}>
                {submitting ? 'Saving...' : editingFaqId ? 'Save Changes' : 'Add FAQ'}
              </button>

              {editingFaqId && (
                <button type="button" className="secondary-button" onClick={resetFaqForm}>
                  Cancel
                </button>
              )}
            </div>
          </form>
        </div>

        <div className="announcement-list-card">
          <div className="announcement-card-header">
            <div className="announcement-icon">▤</div>
            <div>
              <h3>Chatbot Knowledge Base</h3>
              <p>FAQ entries available to the chatbot when a question matches.</p>
            </div>
          </div>

          {loadingFaqs ? (
            <p>Loading FAQs...</p>
          ) : faqs.length === 0 ? (
            <p>No FAQs added yet.</p>
          ) : (
            <div className="faq-list" ref={faqListRef}>
              {faqs.map((faq) => (
                <div className="faq-item" key={faq.id}>
                  <div className="faq-item-header">
                    <strong>{faq.question}</strong>

                    <div className="faq-item-actions">
                      <button
                        type="button"
                        className="faq-edit-button"
                        onClick={() => startEditFaq(faq)}
                      >
                        Edit
                      </button>

                      <button
                        type="button"
                        className="faq-delete-button"
                        onClick={() => handleDeleteFaq(faq.id)}
                      >
                        Delete
                      </button>
                    </div>
                  </div>

                  <p>{faq.answer}</p>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>

      <section className="blocked-words-section">
        <div className="blocked-words-heading">
          <div>
            <h2>Chatbot Word Filter</h2>
            <p>
              Manage words and phrases the mobile chatbot will block in English,
              Tagalog, and Cebuano. The filter checks every listed term regardless
              of the selected language.
            </p>
          </div>
        </div>

        <div className="announcement-layout">
          <div className="announcement-form-card">
            <div className="announcement-card-header">
              <div className="announcement-icon">!</div>
              <div>
                <h3>Add a blocked word or phrase</h3>
                <p>Only terms you add here are blocked; there is no built-in list.</p>
              </div>
            </div>

            <form onSubmit={handleAddBlockedWord} className="announcement-form">
              <div className="form-group">
                <label htmlFor="blocked-word">Word or phrase</label>
                <input
                  id="blocked-word"
                  type="text"
                  maxLength={80}
                  value={blockedWord}
                  onChange={(event) => setBlockedWord(event.target.value)}
                  placeholder="Enter a word or phrase"
                  required
                />
              </div>

              <div className="form-group">
                <label htmlFor="blocked-word-language">Language</label>
                <select
                  id="blocked-word-language"
                  value={blockedWordLanguage}
                  onChange={(event) => setBlockedWordLanguage(event.target.value)}
                >
                  <option>English</option>
                  <option>Tagalog</option>
                  <option>Cebuano</option>
                  <option>Mixed / Other</option>
                </select>
              </div>

              {blockedWordsError && (
                <p className="blocked-words-error" role="alert">{blockedWordsError}</p>
              )}

              <div className="announcement-action-row">
                <button
                  type="submit"
                  className="login-button"
                  disabled={submittingBlockedWord}
                >
                  {submittingBlockedWord ? 'Saving...' : 'Add to blocked list'}
                </button>
              </div>
            </form>
          </div>

          <div className="announcement-list-card">
            <div className="announcement-card-header">
              <div className="announcement-icon">⊘</div>
              <div>
                <h3>Blocked Words</h3>
                <p>These terms are checked before a chat message is sent.</p>
              </div>
            </div>

            {loadingBlockedWords ? (
              <p>Loading blocked words...</p>
            ) : blockedWords.length === 0 ? (
              <p>No blocked words have been added.</p>
            ) : (
              <div className="blocked-word-list" ref={blockedWordListRef}>
                {blockedWords.map((item) => (
                  <div className="blocked-word-item" key={item.id}>
                    <div>
                      <strong>{item.word}</strong>
                      <span>{item.language || 'Mixed / Other'}</span>
                    </div>
                    <button
                      type="button"
                      className="faq-delete-button"
                      onClick={() => handleDeleteBlockedWord(item)}
                    >
                      Remove
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      </section>
    </div>
  );
}

/* ============================================================
   USERS PAGE
============================================================ */

function UsersPage() {
  const [firstName, setFirstName] = useState('');
  const [lastName, setLastName] = useState('');
  const [studentId, setStudentId] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [editingId, setEditingId] = useState(null);
  const [submitting, setSubmitting] = useState(false);
  const [students, setStudents] = useState([]);
  const [loadingStudents, setLoadingStudents] = useState(true);

  useEffect(() => {
    loadStudents();
  }, []);

  async function loadStudents() {
    try {
      const data = await getStudents();
      setStudents(data.filter((student) => student.role === 'student'));
    } catch (error) {
      console.error('Failed to load students:', error);
      setStudents([]);
    } finally {
      setLoadingStudents(false);
    }
  }

  const resetForm = () => {
    setFirstName('');
    setLastName('');
    setStudentId('');
    setEmail('');
    setPassword('');
    setEditingId(null);
  };

  const handleCancelEdit = () => {
    resetForm();
  };

  const handleSubmit = async (event) => {
    event.preventDefault();

    if (!firstName.trim() || !lastName.trim() || !studentId.trim() || !email.trim()) {
      alert('Please fill in all student details.');
      return;
    }

    if (!editingId && password.length < 6) {
      alert('Password must be at least 6 characters long.');
      return;
    }

    try {
      setSubmitting(true);

      if (editingId) {
        await updateStudentAccount(editingId, {
          firstName,
          lastName,
          studentId,
        });
        alert('Student updated successfully.');
      } else {
        await createStudentAccount({
          firstName,
          lastName,
          studentId,
          email,
          password,
        });
        alert('Student account created successfully.');
      }

      resetForm();
      await loadStudents();
    } catch (error) {
      alert(error.message || 'Failed to save student account.');
    } finally {
      setSubmitting(false);
    }
  };

  const startEdit = (student) => {
    setFirstName(student.firstName || '');
    setLastName(student.lastName || '');
    setStudentId(student.studentId || '');
    setEmail(student.email || '');
    setPassword('');
    setEditingId(student.id);
  };

  const handlePasswordReset = async (student) => {
    if (!student.email) {
      alert('This student does not have an email address on file.');
      return;
    }

    try {
      await resetStudentPassword(student.email);
      alert('A password reset email has been sent to the student.');
    } catch (error) {
      alert(error.message || 'Failed to send reset email.');
    }
  };

  const handleDelete = async (student) => {
    const confirmed = window.confirm(
      `Delete student ${student.firstName} ${student.lastName}? They will no longer be able to sign in to the app.`,
    );

    if (!confirmed) {
      return;
    }

    try {
      await deleteStudentAccount(student.id);
      alert(
        'Student deleted. They can no longer sign in to the app.\n\n'
          + 'To reuse their email for a new account, also delete it in Firebase Console > Authentication.',
      );
      await loadStudents();
      if (editingId === student.id) {
        resetForm();
      }
    } catch (error) {
      alert(error.message || 'Failed to delete student.');
    }
  };

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Student Management</h1>
          <p>Create and review student accounts in the system.</p>
        </div>
      </div>

      <div className="announcement-layout">
        <div className="announcement-form-card">
          <div className="announcement-card-header">
            <div className="announcement-icon">♙</div>
            <div>
              <h3>{editingId ? 'Edit Student' : 'Add Student'}</h3>
              <p>{editingId ? 'Update the selected student record.' : 'Create a student account and assign their login credentials.'}</p>
            </div>
          </div>

          <form onSubmit={handleSubmit} className="announcement-form">
            <div className="form-group">
              <label>First Name</label>
              <input
                type="text"
                value={firstName}
                onChange={(event) => setFirstName(event.target.value)}
                required
              />
            </div>

            <div className="form-group">
              <label>Last Name</label>
              <input
                type="text"
                value={lastName}
                onChange={(event) => setLastName(event.target.value)}
                required
              />
            </div>

            <div className="form-group">
              <label>Student ID</label>
              <input
                type="text"
                value={studentId}
                onChange={(event) => setStudentId(event.target.value)}
                required
              />
            </div>

            <div className="form-group">
              <label>Email</label>
              <input
                type="email"
                value={email}
                onChange={(event) => setEmail(event.target.value)}
                readOnly={Boolean(editingId)}
                title={editingId ? 'The email is the student\'s login and cannot be changed here.' : undefined}
                style={editingId ? { background: '#f1f5f9', color: '#64748b', cursor: 'not-allowed' } : undefined}
                required
              />
            </div>

            {/* Only a server with admin access can set another user's password,
                so existing students change theirs through a reset email. */}
            <div className="form-group">
              <label>Password</label>
              {editingId ? (
                <p style={{ margin: 0, fontSize: 13, lineHeight: 1.5, color: '#64748b' }}>
                  Passwords can't be changed here. Use <strong>Reset Password</strong> in the
                  student list to email the student a link to choose a new one.
                </p>
              ) : (
                <input
                  type="password"
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  placeholder="Create student password"
                  required
                />
              )}
            </div>

            <div className="announcement-action-row">
              <button type="submit" className="login-button" disabled={submitting}>
                {submitting ? 'Saving...' : editingId ? 'Update Student' : 'Add Student'}
              </button>

              {editingId && (
                <button type="button" className="secondary-button" onClick={handleCancelEdit}>
                  Cancel
                </button>
              )}
            </div>
          </form>
        </div>

        <div className="announcement-stream-card">
          <div className="announcement-card-header compact">
            <div>
              <h3>Registered Students</h3>
              <p>Latest student records</p>
            </div>
          </div>

          <div className="announcement-list">
            {loadingStudents ? (
              <div className="announcement-empty">
                <strong>Loading students...</strong>
              </div>
            ) : students.length === 0 ? (
              <div className="announcement-empty">
                <div className="announcement-empty-icon">♙</div>
                <strong>No students yet</strong>
                <span>New student accounts will appear here.</span>
              </div>
            ) : (
              students.map((student) => (
                <div className="announcement-item" key={student.id}>
                  <div className="announcement-badge">{student.studentId || 'ID'}</div>
                  <div className="announcement-copy">
                    <strong>{student.firstName} {student.lastName}</strong>
                    <span>
                      {student.email}
                      {userTypeLabels[student.userType] && ` · ${userTypeLabels[student.userType]}`}
                    </span>
                  </div>
                  <div className="announcement-action-row" style={{ marginLeft: 'auto' }}>
                    <button
                      type="button"
                      className="announcement-edit-button"
                      onClick={() => startEdit(student)}
                    >
                      Edit
                    </button>
                    <button
                      type="button"
                      className="announcement-edit-button"
                      style={{ background: '#dbeafe', color: '#1d4ed8' }}
                      onClick={() => handlePasswordReset(student)}
                    >
                      Reset Password
                    </button>
                    <button
                      type="button"
                      className="announcement-edit-button"
                      style={{ background: '#ffe8e8', color: '#dc2626' }}
                      onClick={() => handleDelete(student)}
                    >
                      Delete
                    </button>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>
      </div>

    </div>
  );
}

/* ============================================================
   ADMIN STAFF PAGE
============================================================ */

function AdminStaffPage() {
  const [firstName, setFirstName] = useState('');
  const [lastName, setLastName] = useState('');
  const [email, setEmail] = useState('');
  const [admins, setAdmins] = useState([]);
  const [loadingAdmins, setLoadingAdmins] = useState(true);
  const [loadError, setLoadError] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [resendingId, setResendingId] = useState(null);
  const [removingId, setRemovingId] = useState(null);

  useEffect(() => {
    return subscribeToAdminStaff(
      (users) => {
        setAdmins(users);
        setLoadError('');
        setLoadingAdmins(false);
      },
      (error) => {
        console.error('Failed to load admin staff:', error);
        setLoadError(error.message || 'Failed to load admin staff.');
        setLoadingAdmins(false);
      },
    );
  }, []);

  async function handleSubmit(event) {
    event.preventDefault();
    if (!firstName.trim() || !lastName.trim() || !email.trim()) {
      alert("Please fill in the staff member's name and email.");
      return;
    }

    try {
      setSubmitting(true);
      const result = await createAdminStaffAccount({ firstName, lastName, email });
      setFirstName('');
      setLastName('');
      setEmail('');

      if (result.invitationSent) {
        alert('Admin staff account created. A password setup email was sent.');
      } else {
        alert(
          'Admin staff account was created, but the password setup email could not be sent. '
            + `${result.invitationError} Use “Resend Setup Email” in the staff list to try again.`,
        );
      }
    } catch (error) {
      alert(error.message || 'Failed to add admin staff.');
    } finally {
      setSubmitting(false);
    }
  }

  async function handleResendSetupEmail(admin) {
    if (!admin.email) {
      alert('This admin account has no email address.');
      return;
    }

    try {
      setResendingId(admin.id);
      await resetStudentPassword(admin.email);
      alert(`A password setup email was sent to ${admin.email}.`);
    } catch (error) {
      alert(error.message || 'Failed to send the password setup email.');
    } finally {
      setResendingId(null);
    }
  }

  async function handleRemoveAdmin(admin) {
    if (admin.id === auth.currentUser?.uid) {
      alert('You cannot remove your own admin account.');
      return;
    }

    if (admins.length <= 1) {
      alert('At least one admin account must remain.');
      return;
    }

    const confirmed = window.confirm(
      `Remove ${admin.firstName} ${admin.lastName} as admin? Their AskUC profile `
        + 'will be deleted and they will lose app access. Their Firebase Authentication '
        + 'login will remain; delete it separately in Firebase Console if you need '
        + 'to reuse their email.',
    );
    if (!confirmed) return;

    try {
      setRemovingId(admin.id);
      await removeAdminStaffAccount(admin.id);
      alert(
        'Admin access was removed. The Firebase Authentication login still exists; '
          + 'remove it separately in Firebase Console if needed.',
      );
    } catch (error) {
      alert(error.message || 'Failed to remove admin staff.');
    } finally {
      setRemovingId(null);
    }
  }

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Admin Staff</h1>
          <p>Add administrators who can manage the AskUC portal.</p>
        </div>
      </div>

      <div className="announcement-layout">
        <div className="announcement-form-card">
          <div className="announcement-card-header">
            <div className="announcement-icon">♟</div>
            <div>
              <h3>Add Admin Staff</h3>
              <p>They’ll receive an email to set their own password.</p>
            </div>
          </div>

          <form onSubmit={handleSubmit} className="announcement-form">
            <div className="form-group">
              <label htmlFor="admin-staff-first-name">First Name</label>
              <input
                id="admin-staff-first-name"
                type="text"
                value={firstName}
                onChange={(event) => setFirstName(event.target.value)}
                autoComplete="given-name"
                required
              />
            </div>

            <div className="form-group">
              <label htmlFor="admin-staff-last-name">Last Name</label>
              <input
                id="admin-staff-last-name"
                type="text"
                value={lastName}
                onChange={(event) => setLastName(event.target.value)}
                autoComplete="family-name"
                required
              />
            </div>

            <div className="form-group">
              <label htmlFor="admin-staff-email">Email</label>
              <input
                id="admin-staff-email"
                type="email"
                value={email}
                onChange={(event) => setEmail(event.target.value)}
                autoComplete="email"
                required
              />
            </div>

            <div className="announcement-action-row">
              <button type="submit" className="login-button" disabled={submitting}>
                {submitting ? 'Creating...' : 'Add Admin Staff'}
              </button>
            </div>
          </form>
        </div>

        <div className="announcement-stream-card">
          <div className="announcement-card-header compact">
            <div>
              <h3>Admin Accounts</h3>
              <p>{admins.length} administrator{admins.length === 1 ? '' : 's'}</p>
            </div>
          </div>

          <div className="announcement-list">
            {loadingAdmins ? (
              <div className="announcement-empty"><strong>Loading admin staff...</strong></div>
            ) : loadError ? (
              <div className="announcement-empty"><strong>{loadError}</strong></div>
            ) : admins.length === 0 ? (
              <div className="announcement-empty">
                <div className="announcement-empty-icon">♟</div>
                <strong>No admin accounts found</strong>
                <span>New admin staff will appear here.</span>
              </div>
            ) : (
              admins.map((admin) => (
                <div className="announcement-item" key={admin.id}>
                  <div className="announcement-badge">AD</div>
                  <div className="announcement-copy">
                    <strong>{admin.firstName} {admin.lastName}</strong>
                    <span>{admin.email}</span>
                  </div>
                  <div
                    className="announcement-action-row"
                    style={{ marginLeft: 'auto', flexWrap: 'wrap', justifyContent: 'flex-end' }}
                  >
                    <button
                      type="button"
                      className="announcement-edit-button"
                      disabled={resendingId === admin.id || removingId === admin.id}
                      onClick={() => handleResendSetupEmail(admin)}
                    >
                      {resendingId === admin.id ? 'Sending...' : 'Resend Setup Email'}
                    </button>
                    <button
                      type="button"
                      className="announcement-edit-button"
                      style={{ background: '#ffe8e8', color: '#dc2626' }}
                      disabled={
                        admins.length <= 1
                        || admin.id === auth.currentUser?.uid
                        || resendingId === admin.id
                        || removingId === admin.id
                      }
                      title={
                        admin.id === auth.currentUser?.uid
                          ? 'You cannot remove your own account.'
                          : admins.length <= 1
                          ? 'At least one admin must remain.'
                          : undefined
                      }
                      onClick={() => handleRemoveAdmin(admin)}
                    >
                      {removingId === admin.id ? 'Removing...' : 'Remove Admin'}
                    </button>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

/* ============================================================
   ANNOUNCEMENTS PAGE
============================================================ */

function AnnouncementsPage() {
  const [title, setTitle] = useState('');
  const [message, setMessage] = useState('');
  const [type, setType] = useState('enrollment');
  const [editingId, setEditingId] = useState(null);
  const [loading, setLoading] = useState(false);
  const [announcements, setAnnouncements] = useState([]);

  // Announcements posted before there were types count as enrollment ones,
  // as they do in the app.
  const typeOf = (announcement) =>
    announcementTypes.find((item) => item.value === announcement.type) ?? announcementTypes[0];

  useEffect(() => {
    const unsubscribe = subscribeToAnnouncements((items) => {
      setAnnouncements(items);
    });

    return () => unsubscribe && unsubscribe();
  }, []);

  async function loadAnnouncements() {
    try {
      const data = await getAnnouncements();
      setAnnouncements(data);
    } catch (error) {
      console.error('Failed to load announcements:', error);
      setAnnouncements([]);
    }
  }

  const resetForm = () => {
    setTitle('');
    setMessage('');
    setType('enrollment');
    setEditingId(null);
  };

  const handleSubmit = async (event) => {
    event.preventDefault();

    if (!title.trim() || !message.trim()) {
      alert('Please enter both a title and message.');
      return;
    }

    try {
      setLoading(true);

      if (editingId) {
        await updateAnnouncement(editingId, { title, message, type });
        alert('Announcement updated successfully.');
      } else {
        await createAnnouncement({ title, message, type });
        alert('Announcement published successfully.');
      }

      resetForm();
      await loadAnnouncements();
    } catch (error) {
      alert(error.message || 'Failed to save announcement.');
    } finally {
      setLoading(false);
    }
  };

  const startEdit = (announcement) => {
    setTitle(announcement.title || '');
    setMessage(announcement.message || '');
    setType(typeOf(announcement).value);
    setEditingId(announcement.id);
  };

  const handleDelete = async (announcementId) => {
    const confirmed = window.confirm('Delete this announcement?');

    if (!confirmed) {
      return;
    }

    try {
      await deleteAnnouncement(announcementId);
      await loadAnnouncements();
    } catch (error) {
      alert(error.message || 'Failed to delete announcement.');
    }
  };

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Announcements</h1>
          <p>Create and broadcast university announcements.</p>
        </div>
      </div>

      <div className="announcement-layout">
        <div className="announcement-form-card">
          <div className="announcement-card-header">
            <div className="announcement-icon">⚑</div>
            <div>
              <h3>{editingId ? 'Edit Announcement' : 'Create Announcement'}</h3>
              <p>{editingId ? 'Update the selected message.' : 'Share a new update with students.'}</p>
            </div>
          </div>

          <form onSubmit={handleSubmit} className="announcement-form">
            <div className="form-group">
              <label>Title</label>
              <input
                type="text"
                placeholder="Announcement title"
                value={title}
                onChange={(event) => setTitle(event.target.value)}
                required
              />
            </div>

            <div className="form-group">
              <label>Type</label>
              <select value={type} onChange={(event) => setType(event.target.value)}>
                {announcementTypes.map((item) => (
                  <option key={item.value} value={item.value}>
                    {item.label}
                  </option>
                ))}
              </select>
            </div>

            <div className="form-group">
              <label>Message</label>
              <textarea
                rows="6"
                placeholder="Write your announcement here..."
                value={message}
                onChange={(event) => setMessage(event.target.value)}
                required
              />
            </div>

            <div className="announcement-action-row">
              <button type="submit" className="login-button" disabled={loading}>
                {loading ? 'Saving...' : editingId ? 'Update Announcement' : 'Publish Announcement'}
              </button>

              {editingId && (
                <button type="button" className="secondary-button" onClick={resetForm}>
                  Cancel
                </button>
              )}
            </div>
          </form>
        </div>

        <div className="announcement-stream-card">
          <div className="announcement-card-header compact">
            <div>
              <h3>Published Announcements</h3>
              <p>Latest campus updates</p>
            </div>
          </div>

          <div className="announcement-list">
            {announcements.length === 0 ? (
              <div className="announcement-empty">
                <div className="announcement-empty-icon">⚑</div>
                <strong>No announcements yet</strong>
                <span>Your published updates will appear here.</span>
              </div>
            ) : (
              announcements.map((announcement, index) => (
                <div className="announcement-item" key={announcement.id || index}>
                  <div className="announcement-badge">{index + 1}</div>
                  <div className="announcement-copy">
                    <span className={`announcement-type ${typeOf(announcement).value}`}>
                      {typeOf(announcement).label}
                    </span>
                    <strong>{announcement.title}</strong>
                    <span>{announcement.message}</span>
                  </div>

                  <div className="announcement-item-actions">
                    <button
                      type="button"
                      className="announcement-edit-button"
                      onClick={() => startEdit(announcement)}
                    >
                      Edit
                    </button>

                    <button
                      type="button"
                      className="secondary-button small-button"
                      onClick={() => handleDelete(announcement.id)}
                    >
                      Delete
                    </button>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

/* ============================================================
   MAP PAGE
============================================================ */

// What the map calls a floor, e.g. "5F". In campus_graph.json the ground floor
// is floor 0, "1F", and the mezzanine is floor 1, "MZ".
const floorLabel = (floor) => ({ 0: '1F', 1: 'MZ' })[Number(floor)] ?? `${floor}F`;

// The floor plans the mobile app draws its map on, by floor.
const floorPlanImages = {
  0: floor1Plan,
  1: mezzaninePlan,
  2: floor2Plan,
  3: floor3Plan,
  4: floor4Plan,
  5: floor5Plan,
  6: floor6Plan,
  7: floor7Plan,
};

const campusStairwells = groupStairwells(campusGraph);
const campusDoors = listDoors(campusGraph);
const unconnectedPoints = findUnconnected(campusGraph);

function MapPage() {
  const floors = campusGraph.floors;
  const [floor, setFloor] = useState(floors[0].floor);
  const [closures, setClosures] = useState({});
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    const unsubscribe = subscribeToMapClosures(
      (items) => {
        setClosures(Object.fromEntries(items.map((item) => [item.id, item])));
        setLoading(false);
        setError('');
      },
      (subscriptionError) => {
        console.error('Failed to load map closures:', subscriptionError);
        setError(
          'Could not load closed stairs, elevators and doors. Deploy the Firestore '
            + 'rules in the Database folder, then reload this page.',
        );
        setLoading(false);
      },
    );

    return () => unsubscribe();
  }, []);

  const shownFloor = floors.find((item) => item.floor === floor);
  const closedCount = Object.keys(closures).length;
  const locked = loading || saving || Boolean(error);

  async function save(change) {
    setSaving(true);

    try {
      await change();
    } catch (saveError) {
      alert(
        saveError?.code === 'permission-denied'
          ? 'Firestore permission denied. Deploy the Firestore rules in the Database folder first.'
          : saveError.message || 'Failed to update the map.',
      );
    } finally {
      setSaving(false);
    }
  }

  function closeStops(stops, label) {
    const reason = window.prompt(
      `Close ${label}? Students' routes will avoid it right away.\n\n`
        + 'Reason (optional). Students see it when this blocks their way, '
        + 'e.g. Under maintenance, or Use the 3F entrance:',
      '',
    );
    if (reason === null) {
      return;
    }

    save(() => closeMapStops(stops, reason));
  }

  function reopenStops(stops, label) {
    if (!window.confirm(`Reopen ${label}? Students' routes can use it again.`)) {
      return;
    }

    save(() => reopenMapStops(stops));
  }

  function toggleStop(stop) {
    setFloor(stop.floor);

    if (closures[stop.id]) {
      reopenStops([stop], stop.name);
    } else {
      closeStops([stop], stop.name);
    }
  }

  return (
    <div className="module-page">

      <div className="module-heading">
        <div>
          <h1>Campus Map</h1>
          <p>
            Every point mapped in the AskUC app. Close stairs, elevators or doors
            that are out of service, and students&apos; routes avoid them right away.
          </p>
        </div>
      </div>

      <div className="map-summary">
        <div className="map-summary-card">
          <span>Mapped points</span>
          <strong>{campusGraph.nodes.length}</strong>
        </div>
        <div className="map-summary-card">
          <span>Walkable links</span>
          <strong>{campusGraph.edges.length}</strong>
        </div>
        <div className="map-summary-card">
          <span>Stairs and elevators</span>
          <strong>{campusStairwells.length}</strong>
        </div>
        <div className={`map-summary-card ${closedCount > 0 ? 'warning' : ''}`}>
          <span>Closed points</span>
          <strong>{loading ? '—' : closedCount}</strong>
        </div>
      </div>

      {error && (
        <div className="map-alert" role="alert">
          {error}
        </div>
      )}

      <div className="map-management">

        <section className="map-preview">
          <div className="map-preview-header">
            <div>
              <h3>{shownFloor.building} · {floorLabel(floor)}</h3>
              <p>Click an S (stairs), E (elevator) or D (door) to close or reopen it.</p>
            </div>

            <div className="map-floor-tabs" role="tablist" aria-label="Floor">
              {floors.map((item) => (
                <button
                  key={item.floor}
                  type="button"
                  role="tab"
                  aria-selected={item.floor === floor}
                  className={item.floor === floor ? 'active' : ''}
                  onClick={() => setFloor(item.floor)}
                >
                  {floorLabel(item.floor)}
                </button>
              ))}
            </div>
          </div>

          <FloorPlanView
            floor={shownFloor}
            closures={closures}
            locked={locked}
            onToggleStop={toggleStop}
          />

          <div className="map-legend">
            <span><i className="legend-dot place" /> Room or office</span>
            <span><i className="legend-dot hall" /> Corridor point</span>
            <span><i className="legend-dot open" /> Open stairs, elevator or door</span>
            <span><i className="legend-dot closed" /> Closed</span>
          </div>
        </section>

        <aside className="location-list">
          <h3>Stairs and Elevators</h3>
          <p className="map-panel-note">
            Close the stop on one floor, or the whole stairwell or elevator.
          </p>

          {campusStairwells.map((stairwell) => (
            <StairwellItem
              key={stairwell.id}
              stairwell={stairwell}
              closures={closures}
              locked={locked}
              onToggleStop={toggleStop}
              onClose={() => closeStops(stairwell.stops, stairwell.name)}
              onReopen={() => reopenStops(
                stairwell.stops.filter((stop) => closures[stop.id]),
                stairwell.name,
              )}
            />
          ))}

          {campusDoors.length > 0 && (
            <>
              <h3>Doors</h3>
              <p className="map-panel-note">
                Close a locked door, and routes won&apos;t go through it. Places with
                no other way in can&apos;t be routed to until it reopens.
              </p>

              {campusDoors.map((door) => (
                <DoorItem
                  key={door.id}
                  door={door}
                  closure={closures[door.id]}
                  locked={locked}
                  onToggle={() => toggleStop(door)}
                />
              ))}
            </>
          )}

          <div className="map-check">
            <h3>Mapping Check</h3>
            {unconnectedPoints.length === 0 ? (
              <p className="map-check-ok">
                All {campusGraph.nodes.length} points are connected, so every place
                can be routed to.
              </p>
            ) : (
              <>
                <p className="map-check-problem">
                  {unconnectedPoints.length} point(s) are not connected, so no route
                  can reach them. Link them in the map editor:
                </p>
                <ul>
                  {unconnectedPoints.map((point) => (
                    <li key={point.id}>{floorLabel(point.floor)} · {point.name}</li>
                  ))}
                </ul>
              </>
            )}
          </div>
        </aside>

      </div>

      <OfficeInfoPanel />

    </div>
  );
}

/* ============================================================
   FLOOR PLAN VIEW
============================================================ */

// The floor's plan image with its mapped points and links drawn on top. The
// SVG uses the plan's pixels as units, so every point lands where it was mapped.
function FloorPlanView({ floor, closures, locked, onToggleStop }) {
  const nodes = campusGraph.nodes.filter((node) => node.floor === floor.floor);
  const nodesById = new Map(nodes.map((node) => [node.id, node]));
  const links = campusGraph.edges.filter(
    (edge) => nodesById.has(edge.from) && nodesById.has(edge.to),
  );

  function onStopKey(event, stop) {
    if (!locked && (event.key === 'Enter' || event.key === ' ')) {
      event.preventDefault();
      onToggleStop(stop);
    }
  }

  return (
    <div className="floor-plan">
      <img
        src={floorPlanImages[floor.floor]}
        alt={`${floor.building} ${floorLabel(floor.floor)} floor plan`}
      />

      <svg viewBox={`0 0 ${floor.image_width} ${floor.image_height}`}>
        {links.map((edge) => {
          const a = nodesById.get(edge.from);
          const b = nodesById.get(edge.to);

          return (
            <line
              key={`${edge.from}-${edge.to}`}
              className="floor-plan-link"
              x1={a.x}
              y1={a.y}
              x2={b.x}
              y2={b.y}
            />
          );
        })}

        {nodes.filter((node) => !isStop(node) && !isDoor(node)).map((node) => (
          <circle
            key={node.id}
            className={`floor-plan-point ${node.kind === 'hall' ? 'hall' : 'place'}`}
            cx={node.x}
            cy={node.y}
            r={node.kind === 'hall' ? 4 : 7}
          >
            <title>{node.kind === 'hall' ? `Corridor point ${node.name}` : node.name}</title>
          </circle>
        ))}

        {nodes.filter((node) => isStop(node) || isDoor(node)).map((stop) => {
          const closed = Boolean(closures[stop.id]);
          let letter = 'S';
          if (stop.kind === 'elevator') {
            letter = 'E';
          } else if (isDoor(stop)) {
            letter = 'D';
          }

          return (
            <g
              key={stop.id}
              className={`floor-plan-stop ${closed ? 'closed' : ''} ${locked ? 'locked' : ''}`}
              role="button"
              tabIndex={locked ? -1 : 0}
              aria-label={`${stop.name}, ${closed ? 'closed' : 'open'}`}
              onClick={() => !locked && onToggleStop(stop)}
              onKeyDown={(event) => onStopKey(event, stop)}
            >
              <title>
                {`${stop.name}: ${closed ? 'closed, click to reopen' : 'open, click to close'}`}
              </title>
              <circle cx={stop.x} cy={stop.y} r={14} />
              <text x={stop.x} y={stop.y} dy="0.35em">
                {letter}
              </text>
            </g>
          );
        })}
      </svg>
    </div>
  );
}

/* ============================================================
   STAIRWELL ITEM
============================================================ */

function StairwellItem({
  stairwell,
  closures,
  locked,
  onToggleStop,
  onClose,
  onReopen,
}) {
  const closedStops = stairwell.stops.filter((stop) => closures[stop.id]);
  const reason = closedStops.map((stop) => closures[stop.id].reason).find(Boolean);

  let status = 'Open on every floor';
  if (closedStops.length === stairwell.stops.length) {
    status = 'Closed on every floor';
  } else if (closedStops.length > 0) {
    status = `Closed on ${closedStops.map((stop) => floorLabel(stop.floor)).join(', ')}`;
  }

  return (
    <div className={`stairwell-item ${closedStops.length > 0 ? 'has-closed' : ''}`}>
      <div className="location-icon">
        {stairwell.kind === 'elevator' ? 'E' : 'S'}
      </div>

      <div className="location-info">
        <strong>{stairwell.name}</strong>
        <span>{reason ? `${status} · ${reason}` : status}</span>

        <div className="stop-chips">
          {stairwell.stops.map((stop) => {
            const closed = Boolean(closures[stop.id]);

            return (
              <button
                key={stop.id}
                type="button"
                className={`stop-chip ${closed ? 'closed' : ''}`}
                disabled={locked}
                title={`${stop.name}: ${closed ? 'closed, click to reopen' : 'open, click to close'}`}
                onClick={() => onToggleStop(stop)}
              >
                {floorLabel(stop.floor)}
              </button>
            );
          })}
        </div>
      </div>

      {closedStops.length > 0 ? (
        <button type="button" className="small-button" disabled={locked} onClick={onReopen}>
          Reopen
        </button>
      ) : (
        <button type="button" className="small-button danger" disabled={locked} onClick={onClose}>
          Close
        </button>
      )}
    </div>
  );
}

/* ============================================================
   DOOR ITEM
============================================================ */

function DoorItem({ door, closure, locked, onToggle }) {
  let status = 'Open';
  if (closure) {
    status = closure.reason ? `Closed · ${closure.reason}` : 'Closed';
  }

  return (
    <div className={`stairwell-item ${closure ? 'has-closed' : ''}`}>
      <div className="location-icon">D</div>

      <div className="location-info">
        <strong>{floorLabel(door.floor)} · {door.name}</strong>
        <span>{status}</span>
      </div>

      {closure ? (
        <button type="button" className="small-button" disabled={locked} onClick={onToggle}>
          Reopen
        </button>
      ) : (
        <button type="button" className="small-button danger" disabled={locked} onClick={onToggle}>
          Close
        </button>
      )}
    </div>
  );
}

/* ============================================================
   OFFICE INFORMATION
============================================================ */

// The pictures bundled with the app, by file name, to preview the office.
const bundledPlaceImages = Object.fromEntries(
  Object.entries(
    import.meta.glob('@askuc-assets/place_info/images/*.{jpg,jpeg,png,webp}', {
      eager: true,
      query: '?url',
      import: 'default',
    }),
  ).map(([path, url]) => [path.split('/').pop(), url]),
);
// Place types an admin can add information and a picture to, keyed by the
// map node's kind in campus_graph.json.
const placeKindLabels = {
  office: 'Offices',
  classroom: 'Classrooms',
  lab: 'Labs',
  facility: 'Facilities',
  entrance: 'Entrances',
};
const placeKindById = Object.fromEntries(
  campusGraph.nodes.map((node) => [node.id, node.kind]),
);

// place_info.json has the offices, labs, facilities and entrances. Every other
// place of a kind above (the classrooms) starts with empty details; the app
// shows whatever an admin saves for it, found by the place's id.
const bundledPlaceIds = new Set((placeInfoDefaults.places || []).map((place) => place.id));
const floorOrder = ['1F', 'MZ', '2F', '3F', '4F', '5F', '6F', '7F'];
const officeDefaults = [
  ...(placeInfoDefaults.places || []),
  ...campusGraph.nodes
    .filter((node) => placeKindLabels[node.kind] && node.name && !bundledPlaceIds.has(node.id))
    .map((node) => ({
      id: node.id,
      name: node.name,
      floor: floorLabel(node.floor),
      image: '',
      days: '',
      hours: [],
      lunch_break: '',
      contact: '',
      note: '',
    })),
];

// Shrinks a photo to at most 900 px wide as a JPEG data URL small enough
// for one Firestore document, lowering the quality until it fits. The
// browser turns phone photos upright as it reads them.
async function shrinkPhoto(file) {
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, 900 / bitmap.width);
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(bitmap.width * scale);
  canvas.height = Math.round(bitmap.height * scale);
  canvas.getContext('2d').drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();

  for (const quality of [0.82, 0.72, 0.6, 0.5, 0.4]) {
    const dataUrl = canvas.toDataURL('image/jpeg', quality);
    if (dataUrl.length <= MAX_PLACE_IMAGE_LENGTH) {
      return dataUrl;
    }
  }
  throw new Error('This picture is too large even after shrinking it. Try a smaller one.');
}

function officeForm(info) {
  return {
    days: info?.days || '',
    hours: (info?.hours || []).join('\n'),
    lunchBreak: info?.lunch_break || '',
    contact: info?.contact || '',
    note: info?.note || '',
  };
}

// Office hours, lunch break and notes students see when they tap an office on
// the app's map. Saving stores them in Firestore, so the app updates right
// away; resetting goes back to the app's place_info.json.
function OfficeInfoPanel() {
  const [edits, setEdits] = useState({});
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [placeId, setPlaceId] = useState(
    (officeDefaults.find((place) => place.name === 'CICS Dean Office') || officeDefaults[0])?.id,
  );
  const [kindFilter, setKindFilter] = useState('all');
  const [form, setForm] = useState(officeForm(null));
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState('');
  // The selected place's uploaded pictures only, so opening this page
  // doesn't download every picture.
  const [uploads, setUploads] = useState([]);
  // Which uploaded picture is shown large, by its slot.
  const [shownSlot, setShownSlot] = useState(null);
  // New names admins gave places, by place id, and the name being typed.
  const [names, setNames] = useState({});
  const [namesError, setNamesError] = useState('');
  const [nameDraft, setNameDraft] = useState('');
  // Places removed from the app's map, by place id.
  const [hidden, setHidden] = useState({});
  const [hiddenError, setHiddenError] = useState('');

  useEffect(() => {
    const unsubscribe = subscribeToHiddenPlaces(
      (items) => {
        setHidden(items);
        setHiddenError('');
      },
      (subscriptionError) => {
        console.error('Failed to load removed places:', subscriptionError);
        setHiddenError(
          'Could not load removed places. Deploy the Firestore rules in the '
            + 'Database folder, then reload this page.',
        );
      },
    );

    return () => unsubscribe();
  }, []);

  useEffect(() => {
    const unsubscribe = subscribeToPlaceNames(
      (items) => {
        setNames(items);
        setNamesError('');
      },
      (subscriptionError) => {
        console.error('Failed to load place names:', subscriptionError);
        setNamesError(
          'Could not load place names. Deploy the Firestore rules in the '
            + 'Database folder, then reload this page.',
        );
      },
    );

    return () => unsubscribe();
  }, []);

  useEffect(() => {
    if (!placeId) {
      return undefined;
    }
    setUploads([]);
    setShownSlot(null);
    const unsubscribe = subscribeToPlaceImages(
      placeId,
      setUploads,
      (subscriptionError) => {
        console.error('Failed to load the uploaded pictures:', subscriptionError);
      },
    );

    return () => unsubscribe();
  }, [placeId]);

  useEffect(() => {
    const unsubscribe = subscribeToPlaceInfo(
      (items) => {
        setEdits(Object.fromEntries(items.map((item) => [item.id, item])));
        setLoading(false);
        setError('');
      },
      (subscriptionError) => {
        console.error('Failed to load office information:', subscriptionError);
        setError(
          'Could not load office information. Deploy the Firestore rules in the '
            + 'Database folder, then reload this page.',
        );
        setLoading(false);
      },
    );

    return () => unsubscribe();
  }, []);

  const place = officeDefaults.find((item) => item.id === placeId);
  const edit = edits[placeId];

  // Show the chosen office's current details, and again whenever they change.
  useEffect(() => {
    setForm(officeForm(edit || place));
  }, [placeId, edit, place]);

  const newName = names[placeId];
  useEffect(() => {
    setNameDraft(newName || place?.name || '');
  }, [placeId, newName, place]);

  if (!place) {
    return null;
  }

  // The name students see in the app.
  const shownName = (item) => names[item.id] || item.name;
  const placeName = shownName(place);

  const pickable = kindFilter === 'all'
    ? officeDefaults
    : officeDefaults.filter((item) => placeKindById[item.id] === kindFilter);
  const floors = [...new Set(pickable.map((item) => item.floor))].sort(
    (a, b) => floorOrder.indexOf(a) - floorOrder.indexOf(b),
  );

  function changeKindFilter(kind) {
    setKindFilter(kind);
    setMessage('');
    const stillShown = kind === 'all' || placeKindById[placeId] === kind;
    if (!stillShown) {
      const first = officeDefaults.find((item) => placeKindById[item.id] === kind);
      if (first) setPlaceId(first.id);
    }
  }
  const bundledImage = place.image ? bundledPlaceImages[place.image] : null;
  const shown = uploads.find((item) => item.slot === shownSlot) || uploads[0];
  const image = shown?.image || bundledImage;
  const freeSlots = [];
  for (let slot = 1; slot <= MAX_PLACE_PICTURES; slot += 1) {
    if (!uploads.some((item) => item.slot === slot)) freeSlots.push(slot);
  }
  const locked = loading || saving || Boolean(error);
  const updatedAt = edit?.updatedAt?.toDate?.();

  function update(field, value) {
    setForm((current) => ({ ...current, [field]: value }));
    setMessage('');
  }

  async function run(change, done) {
    setSaving(true);
    setMessage('');

    try {
      await change();
      setMessage(done);
    } catch (saveError) {
      alert(
        saveError?.code === 'permission-denied'
          ? 'Firestore permission denied. Deploy the Firestore rules in the Database folder first.'
          : saveError.message || 'Failed to save the office information.',
      );
    } finally {
      setSaving(false);
    }
  }

  function onSave(event) {
    event.preventDefault();
    run(
      () => savePlaceInfo(place, { ...form, hours: form.hours.split('\n') }),
      'Saved. Students see the new details the next time they tap this place.',
    );
  }

  // Uploads each picked file into the next free picture slot.
  function onPickPhotos(event) {
    const files = [...(event.target.files || [])];
    event.target.value = ''; // picking the same file again still uploads it
    if (files.length === 0) {
      return;
    }
    if (files.some((file) => !file.type.startsWith('image/'))) {
      alert('Choose picture files only (JPG or PNG).');
      return;
    }
    if (files.length > freeSlots.length) {
      alert(
        `A place can have up to ${MAX_PLACE_PICTURES} pictures. ` +
          `There is room for ${freeSlots.length} more.`,
      );
      return;
    }
    const slots = freeSlots.slice(0, files.length);
    run(
      async () => {
        for (const [i, file] of files.entries()) {
          await savePlaceImage(place, await shrinkPhoto(file), slots[i]);
        }
        setShownSlot(slots[0]);
      },
      `${files.length === 1 ? 'Picture' : `${files.length} pictures`} uploaded. ` +
        'Students see them the next time they tap this place.',
    );
  }

  function onRemovePhoto(slot) {
    if (!window.confirm(`Remove this picture of ${place.name}?`)) {
      return;
    }
    const last = uploads.length === 1;
    run(
      () => removePlaceImage(place, slot),
      last && bundledImage ? "Back to the app's own picture." : 'Picture removed.',
    );
  }

  function onReset() {
    if (!window.confirm(`Go back to the app's original details for ${place.name}?`)) {
      return;
    }
    run(() => resetPlaceInfo(place), "Back to the app's original details.");
  }

  const nameLocked = saving || Boolean(namesError);

  function onSaveName(event) {
    event.preventDefault();
    run(
      () => savePlaceName(place, nameDraft),
      'Name saved. Students see it the next time the map or chatbot loads it.',
    );
  }

  function onResetName() {
    if (!window.confirm(`Go back to the original name "${place.name}"?`)) {
      return;
    }
    run(() => resetPlaceName(place), `Back to the original name, ${place.name}.`);
  }

  const isHidden = Boolean(hidden[placeId]);
  const hiddenCount = officeDefaults.filter((item) => hidden[item.id]).length;
  const hideLocked = saving || Boolean(hiddenError);

  function onHide() {
    if (
      !window.confirm(
        `Remove "${placeName}" (${place.floor}) from the app?\n\n`
          + 'Students will no longer see it on the map, in the place lists or in the '
          + 'chatbot. You can restore it at any time.',
      )
    ) {
      return;
    }
    run(
      () => hidePlace(place, placeName),
      `${placeName} removed. It disappears from the app the next time the map or chatbot loads.`,
    );
  }

  function onRestore() {
    run(() => restorePlace(place), `${placeName} is back on the map.`);
  }

  return (
    <section className="map-preview office-info">
      <div className="map-preview-header">
        <div>
          <h3>Place Information</h3>
          <p>
            Pictures, hours, lunch break and notes students see when they tap an office,
            classroom, lab, facility or entrance on the map. Changes show in the app right
            away.
          </p>
        </div>
      </div>

      {error && (
        <div className="map-alert" role="alert">
          {error}
        </div>
      )}

      <div className="office-info-body">
        <div className="office-info-side">
          <div className="form-group">
            <label htmlFor="place-kind-picker">Type</label>
            <select
              id="place-kind-picker"
              value={kindFilter}
              onChange={(event) => changeKindFilter(event.target.value)}
            >
              <option value="all">All places ({officeDefaults.length})</option>
              {Object.entries(placeKindLabels).map(([kind, label]) => (
                <option key={kind} value={kind}>
                  {label} ({officeDefaults.filter((item) => placeKindById[item.id] === kind).length})
                </option>
              ))}
            </select>
          </div>

          <div className="form-group">
            <label htmlFor="office-picker">Place</label>
            <select
              id="office-picker"
              value={placeId}
              onChange={(event) => {
                setPlaceId(event.target.value);
                setMessage('');
              }}
            >
              {floors.map((floorName) => (
                <optgroup key={floorName} label={floorName}>
                  {pickable
                    .filter((item) => item.floor === floorName)
                    .map((item) => (
                      <option key={item.id} value={item.id}>
                        {shownName(item)}
                        {names[item.id] ? ` (was ${item.name})` : ''}
                        {edits[item.id] ? ' (edited)' : ''}
                        {hidden[item.id] ? ' (removed)' : ''}
                      </option>
                    ))}
                </optgroup>
              ))}
            </select>
          </div>

          <form className="form-group office-info-name" onSubmit={onSaveName}>
            <label htmlFor="place-name">Name shown in the app</label>
            <input
              id="place-name"
              value={nameDraft}
              maxLength={120}
              disabled={nameLocked}
              onChange={(event) => {
                setNameDraft(event.target.value);
                setMessage('');
              }}
            />
            <div className="office-info-photo-actions">
              <button
                type="submit"
                className="small-button"
                disabled={nameLocked || nameDraft.trim() === placeName}
              >
                Save name
              </button>
              {newName && (
                <button
                  type="button"
                  className="small-button"
                  disabled={nameLocked}
                  onClick={onResetName}
                >
                  Use original name
                </button>
              )}
            </div>
            <p className="map-panel-note">
              {namesError
                || (newName
                  ? `Original name: ${place.name}. The chatbot still finds it by that name.`
                  : 'Renames this place on the map, in the place lists and in the chatbot.')}
            </p>
          </form>

          <div className="form-group office-info-remove">
            <label>On the app&apos;s map</label>
            {isHidden && (
              <div className="map-alert" role="status">
                Removed from the app. Students don&apos;t see this place on the map, in the
                place lists or in the chatbot.
              </div>
            )}
            <div className="office-info-photo-actions">
              {isHidden ? (
                <button
                  type="button"
                  className="small-button"
                  disabled={hideLocked}
                  onClick={onRestore}
                >
                  Restore to map
                </button>
              ) : (
                <button
                  type="button"
                  className="small-button danger"
                  disabled={hideLocked}
                  onClick={onHide}
                >
                  Remove from map
                </button>
              )}
            </div>
            <p className="map-panel-note">
              {hiddenError
                || `For rooms or offices that don't exist on that floor. Routes to other places still work. ${
                  hiddenCount === 1 ? '1 place' : `${hiddenCount} places`
                } removed; they're marked "(removed)" in the list above.`}
            </p>
          </div>

          {image ? (
            <img className="office-info-photo" src={image} alt={placeName} />
          ) : (
            <div className="office-info-photo empty">
              No picture yet. Upload one below.
            </div>
          )}

          {uploads.length > 0 && (
            <div className="office-info-thumbs">
              {uploads.map((item, i) => (
                <div
                  key={item.slot}
                  className={`office-info-thumb ${item === shown ? 'selected' : ''}`}
                >
                  <button
                    type="button"
                    className="office-info-thumb-pick"
                    onClick={() => setShownSlot(item.slot)}
                    title={`Picture ${i + 1}`}
                  >
                    <img src={item.image} alt={`${place.name}, picture ${i + 1}`} />
                  </button>
                  <button
                    type="button"
                    className="office-info-thumb-remove"
                    disabled={locked}
                    onClick={() => onRemovePhoto(item.slot)}
                    title="Remove this picture"
                    aria-label={`Remove picture ${i + 1}`}
                  >
                    ×
                  </button>
                </div>
              ))}
            </div>
          )}

          <div className="office-info-photo-actions">
            <label
              className={`small-button office-info-upload ${
                locked || freeSlots.length === 0 ? 'disabled' : ''
              }`}
            >
              {uploads.length === 0 ? 'Upload pictures' : 'Add pictures'}
              <input
                type="file"
                accept="image/*"
                multiple
                disabled={locked || freeSlots.length === 0}
                onChange={onPickPhotos}
              />
            </label>
          </div>
          <p className="map-panel-note">
            {uploads.length > 0 &&
              `${uploads.length} of ${MAX_PLACE_PICTURES} pictures uploaded. ` +
                'Students swipe through them in the app, in this order.'}
            {uploads.length === 0 && bundledImage &&
              `The app's own picture. Upload up to ${MAX_PLACE_PICTURES} to show instead.`}
            {uploads.length === 0 && !bundledImage &&
              `Upload up to ${MAX_PLACE_PICTURES} pictures.`}
          </p>

          <p className="map-panel-note">
            {loading && 'Loading…'}
            {!loading && edit && `Edited in the admin${updatedAt ? ` on ${updatedAt.toLocaleString()}` : ''}.`}
            {!loading && !edit && "Showing the app's original details."}
          </p>
        </div>

        <form className="office-info-form" onSubmit={onSave}>
          <div className="form-group">
            <label htmlFor="office-days">Open (days)</label>
            <input
              id="office-days"
              value={form.days}
              maxLength={80}
              placeholder="e.g. Monday to Friday"
              disabled={locked}
              onChange={(event) => update('days', event.target.value)}
            />
          </div>

          <div className="form-group">
            <label htmlFor="office-hours">Office hours (one per line)</label>
            <textarea
              id="office-hours"
              rows={3}
              value={form.hours}
              placeholder={'e.g. 8:00 AM – 12:00 PM\n1:00 PM – 5:00 PM'}
              disabled={locked}
              onChange={(event) => update('hours', event.target.value)}
            />
          </div>

          <div className="form-group">
            <label htmlFor="office-lunch">Lunch break</label>
            <input
              id="office-lunch"
              value={form.lunchBreak}
              maxLength={60}
              placeholder="e.g. 12:00 PM – 1:00 PM"
              disabled={locked}
              onChange={(event) => update('lunchBreak', event.target.value)}
            />
          </div>

          <div className="form-group">
            <label htmlFor="office-contact">Contact</label>
            <input
              id="office-contact"
              value={form.contact}
              maxLength={120}
              placeholder="e.g. local 123 or office email"
              disabled={locked}
              onChange={(event) => update('contact', event.target.value)}
            />
          </div>

          <div className="form-group">
            <label htmlFor="office-note">Note</label>
            <textarea
              id="office-note"
              rows={2}
              value={form.note}
              maxLength={300}
              placeholder="e.g. Please observe office hours."
              disabled={locked}
              onChange={(event) => update('note', event.target.value)}
            />
          </div>

          <div className="office-info-actions">
            <button type="submit" className="primary-button" disabled={locked}>
              {saving ? 'Saving…' : 'Save changes'}
            </button>
            {edit && (
              <button type="button" className="small-button" disabled={locked} onClick={onReset}>
                Reset to original
              </button>
            )}
            {message && <span className="office-info-message">{message}</span>}
          </div>
        </form>
      </div>
    </section>
  );
}

/* ============================================================
   FEEDBACK AND RATINGS
============================================================ */

function FeedbackPage() {
  const [feedback, setFeedback] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  useEffect(() => {
    const unsubscribe = subscribeToFeedback(
      (items) => {
        setFeedback(items);
        setLoading(false);
        setError('');
      },
      (subscriptionError) => {
        console.error('Failed to load feedback:', subscriptionError);
        setError('Could not load feedback. Check your connection and Firestore permissions.');
        setLoading(false);
      },
    );

    return () => unsubscribe();
  }, []);

  const ratings = feedback
    .map((item) => Number(item.rating))
    .filter((rating) => Number.isInteger(rating) && rating >= 1 && rating <= 5);
  const averageRating = ratings.length
    ? (ratings.reduce((total, rating) => total + rating, 0) / ratings.length).toFixed(1)
    : '—';

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Feedback & Ratings</h1>
          <p>Review anonymous student ratings and feedback about AskUC.</p>
        </div>
      </div>

      <div className="feedback-summary">
        <div className="feedback-summary-card">
          <span>Total submissions</span>
          <strong>{loading ? '—' : feedback.length}</strong>
        </div>
        <div className="feedback-summary-card">
          <span>Average rating</span>
          <strong>{loading ? '—' : averageRating}<span className="feedback-summary-star"> ★</span></strong>
        </div>
      </div>

      <section className="feedback-list-card">
        <div className="announcement-card-header compact">
          <div>
            <h3>Student Feedback</h3>
            <p>Submissions are anonymous.</p>
          </div>
        </div>

        {error ? (
          <div className="feedback-state feedback-error" role="alert">{error}</div>
        ) : loading ? (
          <div className="feedback-state">Loading feedback...</div>
        ) : feedback.length === 0 ? (
          <div className="feedback-state">No feedback has been submitted yet.</div>
        ) : (
          <div className="feedback-list">
            {feedback.map((item) => {
              const rating = Number(item.rating);
              const validRating = Number.isInteger(rating) && rating >= 1 && rating <= 5;
              const createdAt = item.createdAt?.toDate?.();

              return (
                <article className="feedback-item" key={item.id}>
                  <div className="feedback-item-heading">
                    <div>
                      <strong>Anonymous</strong>
                      <div className="feedback-rating" aria-label={validRating ? `${rating} out of 5 stars` : 'Rating unavailable'}>
                        {validRating
                          ? `${'★'.repeat(rating)}${'☆'.repeat(5 - rating)}`
                          : 'Rating unavailable'}
                      </div>
                    </div>
                    <time>
                      {createdAt
                        ? createdAt.toLocaleString()
                        : 'Date unavailable'}
                    </time>
                  </div>
                  <p>{typeof item.message === 'string' ? item.message : 'No written feedback provided.'}</p>
                </article>
              );
            })}
          </div>
        )}
      </section>
    </div>
  );
}

/* ============================================================
   INQUIRY MONITORING
   Reads the questions students send the chatbot (chatbotQueries), so
   admins can spot what is asked most and turn it into an FAQ.
============================================================ */

const inquiryTopicLabels = {
  library_location: 'Library location',
  opening_hours: 'Opening hours',
  office_contact: 'Office contact',
  announcements: 'Announcements',
  faq: 'FAQ',
  general: 'General',
};

function inquiryTopicLabel(intent) {
  if (!intent) return 'General';
  return inquiryTopicLabels[intent]
    || intent.replace(/_/g, ' ').replace(/^./, (letter) => letter.toUpperCase());
}

// Same question typed slightly differently counts once: case, spacing and
// trailing punctuation are ignored.
function normalizeInquiry(text) {
  return text.toLowerCase().replace(/\s+/g, ' ').replace(/[?!.,\s]+$/, '').trim();
}

function InquiriesPage() {
  const [queries, setQueries] = useState([]);
  const [students, setStudents] = useState({});
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [search, setSearch] = useState('');
  const [topic, setTopic] = useState('all');
  const [faqDraft, setFaqDraft] = useState(null);
  const [savingFaq, setSavingFaq] = useState(false);
  const [notice, setNotice] = useState('');

  useEffect(() => {
    const unsubscribe = subscribeToChatbotQueries(
      (items) => {
        setQueries(
          [...items].sort(
            (a, b) => (b.createdAt?.toMillis?.() ?? 0) - (a.createdAt?.toMillis?.() ?? 0),
          ),
        );
        setLoading(false);
        setError('');
      },
      (subscriptionError) => {
        console.error('Failed to load inquiries:', subscriptionError);
        setError('Could not load inquiries. Check your connection and Firestore permissions.');
        setLoading(false);
      },
    );

    getStudents()
      .then((list) => {
        setStudents(Object.fromEntries(list.map((student) => [student.id, student])));
      })
      .catch((loadError) => console.error('Failed to load student names:', loadError));

    return () => unsubscribe();
  }, []);

  const startOfToday = new Date();
  startOfToday.setHours(0, 0, 0, 0);
  const todayCount = queries.filter((item) => {
    const createdAt = item.createdAt?.toDate?.();
    return createdAt && createdAt >= startOfToday;
  }).length;

  const topicCounts = {};
  queries.forEach((item) => {
    const key = item.intent || 'general';
    topicCounts[key] = (topicCounts[key] || 0) + 1;
  });
  const topTopic = Object.entries(topicCounts).sort((a, b) => b[1] - a[1])[0];

  const askedCounts = new Map();
  queries.forEach((item) => {
    if (typeof item.question !== 'string' || !item.question.trim()) return;
    const key = normalizeInquiry(item.question);
    const entry = askedCounts.get(key) || { question: item.question.trim(), count: 0 };
    entry.count += 1;
    askedCounts.set(key, entry);
  });
  const mostAsked = [...askedCounts.values()]
    .filter((entry) => entry.count > 1)
    .sort((a, b) => b.count - a.count)
    .slice(0, 5);

  const searchText = search.trim().toLowerCase();
  const filtered = queries.filter((item) => {
    if (topic !== 'all' && (item.intent || 'general') !== topic) return false;
    if (!searchText) return true;
    const student = students[item.userId];
    const haystack = [
      item.question,
      student?.firstName,
      student?.lastName,
      student?.studentId,
      item.guest ? 'guest' : '',
      userTypeLabels[item.userType],
    ].filter(Boolean).join(' ').toLowerCase();
    return haystack.includes(searchText);
  });
  const shown = filtered.slice(0, 200);

  async function saveFaq(event) {
    event.preventDefault();
    if (!faqDraft) return;
    setSavingFaq(true);
    try {
      await createFaq({ question: faqDraft.question, answer: faqDraft.answer });
      setNotice(`Added to the FAQs: "${faqDraft.question.trim()}"`);
      setFaqDraft(null);
    } catch (saveError) {
      console.error('Failed to add FAQ:', saveError);
      setNotice('Could not add the FAQ. Please try again.');
    } finally {
      setSavingFaq(false);
    }
  }

  function startFaq(question) {
    setNotice('');
    setFaqDraft({ question, answer: '' });
  }

  return (
    <div className="module-page">
      <div className="module-heading">
        <div>
          <h1>Inquiry Monitoring</h1>
          <p>Questions students and guests ask the AskUC chatbot, newest first.</p>
        </div>
      </div>

      <div className="feedback-summary inquiry-summary">
        <div className="feedback-summary-card">
          <span>Total inquiries</span>
          <strong>{loading ? '—' : queries.length}</strong>
        </div>
        <div className="feedback-summary-card">
          <span>Asked today</span>
          <strong>{loading ? '—' : todayCount}</strong>
        </div>
        <div className="feedback-summary-card">
          <span>Most common topic</span>
          <strong>{loading || !topTopic ? '—' : inquiryTopicLabel(topTopic[0])}</strong>
        </div>
      </div>

      {notice && <div className="inquiry-notice" role="status">{notice}</div>}

      {faqDraft && (
        <section className="feedback-list-card inquiry-faq-card">
          <div className="announcement-card-header compact">
            <div>
              <h3>Add as FAQ</h3>
              <p>The chatbot will use this answer for similar questions.</p>
            </div>
          </div>
          <form onSubmit={saveFaq} className="announcement-form">
            <div className="form-group">
              <label>Question</label>
              <input
                type="text"
                value={faqDraft.question}
                onChange={(event) => setFaqDraft({ ...faqDraft, question: event.target.value })}
                required
              />
            </div>
            <div className="form-group">
              <label>Answer</label>
              <textarea
                value={faqDraft.answer}
                onChange={(event) => setFaqDraft({ ...faqDraft, answer: event.target.value })}
                rows="4"
                placeholder="Type the official answer..."
                required
              />
            </div>
            <div className="announcement-action-row">
              <button type="submit" className="login-button" disabled={savingFaq}>
                {savingFaq ? 'Saving...' : 'Add FAQ'}
              </button>
              <button type="button" className="secondary-button" onClick={() => setFaqDraft(null)}>
                Cancel
              </button>
            </div>
          </form>
        </section>
      )}

      {mostAsked.length > 0 && (
        <section className="feedback-list-card inquiry-section">
          <div className="announcement-card-header compact">
            <div>
              <h3>Most Asked Questions</h3>
              <p>Questions asked more than once. Add an FAQ so the chatbot answers them the same way every time.</p>
            </div>
          </div>
          <div className="feedback-list">
            {mostAsked.map((entry) => (
              <div className="feedback-item inquiry-asked" key={entry.question}>
                <p>{entry.question}</p>
                <span className="inquiry-count">{entry.count}×</span>
                <button type="button" className="secondary-button" onClick={() => startFaq(entry.question)}>
                  Add as FAQ
                </button>
              </div>
            ))}
          </div>
        </section>
      )}

      <section className="feedback-list-card inquiry-section">
        <div className="announcement-card-header compact">
          <div>
            <h3>Student Inquiries</h3>
            <p>
              {loading
                ? 'Loading...'
                : `Showing ${shown.length} of ${filtered.length} inquir${filtered.length === 1 ? 'y' : 'ies'}.`}
            </p>
          </div>
        </div>

        <div className="inquiry-filters">
          <input
            type="search"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Search question, name, ID, type or guest..."
          />
          <select value={topic} onChange={(event) => setTopic(event.target.value)}>
            <option value="all">All topics</option>
            {Object.keys(topicCounts).sort().map((key) => (
              <option key={key} value={key}>
                {inquiryTopicLabel(key)} ({topicCounts[key]})
              </option>
            ))}
          </select>
        </div>

        {error ? (
          <div className="feedback-state feedback-error" role="alert">{error}</div>
        ) : loading ? (
          <div className="feedback-state">Loading inquiries...</div>
        ) : shown.length === 0 ? (
          <div className="feedback-state">
            {queries.length === 0 ? 'No inquiries yet.' : 'No inquiries match your search.'}
          </div>
        ) : (
          <div className="feedback-list">
            {shown.map((item) => {
              const student = students[item.userId];
              const name = item.guest
                ? 'Guest'
                : student
                  ? `${student.firstName || ''} ${student.lastName || ''}`.trim() || 'Student'
                  : 'Student';
              // A guest's tag would only repeat their name.
              const typeLabel = item.guest ? '' : userTypeLabels[item.userType];
              const createdAt = item.createdAt?.toDate?.();
              const hasQuestion = typeof item.question === 'string' && item.question.trim();

              return (
                <article className="feedback-item" key={item.id}>
                  <div className="feedback-item-heading">
                    <div>
                      <strong>{name}</strong>
                      {student?.studentId && <span className="inquiry-meta"> · {student.studentId}</span>}
                      <div className="inquiry-tags">
                        <span className="inquiry-tag">{inquiryTopicLabel(item.intent)}</span>
                        {typeLabel && <span className="inquiry-tag muted">{typeLabel}</span>}
                        {item.language && <span className="inquiry-tag muted">{item.language}</span>}
                      </div>
                    </div>
                    <time>{createdAt ? createdAt.toLocaleString() : 'Date unavailable'}</time>
                  </div>
                  {hasQuestion ? (
                    <div className="inquiry-question">
                      <p>{item.question}</p>
                      <button type="button" className="secondary-button" onClick={() => startFaq(item.question.trim())}>
                        Add as FAQ
                      </button>
                    </div>
                  ) : (
                    <p className="inquiry-missing">Question text not recorded (asked before inquiry monitoring was added).</p>
                  )}
                </article>
              );
            })}
          </div>
        )}
      </section>
    </div>
  );
}

/* ============================================================
   PLACEHOLDER MODULE
============================================================ */

function PagePlaceholder({
  icon,
  title,
  description,
  button,
}) {
  return (
    <div className="module-page">

      <div className="module-heading">

        <div>

          <h1>{title}</h1>

          <p>{description}</p>

        </div>

        <button className="primary-button">
          + {button}
        </button>

      </div>

      <div className="empty-module">

        <div className="empty-icon">
          {icon}
        </div>

        <h3>
          {title}
        </h3>

        <p>
          This module is ready for database integration.
        </p>

      </div>

    </div>
  );
}

export default App;
