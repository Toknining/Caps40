import { deleteApp, initializeApp } from 'firebase/app';
import {
  getAuth,
  initializeAuth,
  createUserWithEmailAndPassword,
  onAuthStateChanged,
  sendPasswordResetEmail,
  signInWithEmailAndPassword,
  signOut,
  setPersistence,
  browserLocalPersistence,
  inMemoryPersistence,
} from 'firebase/auth';
import {
  getFirestore,
  collection,
  doc,
  getDoc,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  setDoc,
  where,
  addDoc,
  updateDoc,
  deleteDoc,
  writeBatch,
} from 'firebase/firestore';

const firebaseConfig = {
  apiKey: 'AIzaSyCnxJboguDMIMvYL9-DEOOUlQ48QqUtOsk',
  authDomain: 'askuc-e1aba.firebaseapp.com',
  projectId: 'askuc-e1aba',
  storageBucket: 'askuc-e1aba.firebasestorage.app',
  messagingSenderId: '206861061946',
  appId: '1:206861061946:web:519fd91bb8c9f9a26d8a03',
};

const app = initializeApp(firebaseConfig);
export const auth = getAuth(app);
export const db = getFirestore(app);

// Exists once the first admin account is set up. The Firestore rules only
// allow self-registering as an admin while this document is missing.
const adminSetupRef = doc(db, 'config', 'adminSetup');

export async function checkForAdminAccount() {
  const setupSnapshot = await getDoc(adminSetupRef).catch(() => null);

  if (setupSnapshot?.exists()) {
    return true;
  }

  const usersRef = collection(db, 'students');
  const q = query(usersRef, where('role', '==', 'admin'), limit(1));
  const snapshot = await getDocs(q);
  return !snapshot.empty;
}

async function markAdminSetupComplete() {
  try {
    const setupSnapshot = await getDoc(adminSetupRef);

    if (!setupSnapshot.exists()) {
      await setDoc(adminSetupRef, { createdAt: serverTimestamp() });
    }
  } catch (error) {
    console.warn('Could not mark admin setup as complete:', error);
  }
}

export async function isAdminUser(uid) {
  const profileSnapshot = await getDoc(doc(db, 'students', uid));
  return profileSnapshot.exists() && profileSnapshot.data().role === 'admin';
}

export function subscribeToStudentCount(callback, onError) {
  const usersRef = collection(db, 'students');
  const q = query(usersRef, where('role', '==', 'student'));

  return onSnapshot(q, (snapshot) => callback(snapshot.size), onError);
}

// Every account (students and admins), as { total, students, admins }.
export function subscribeToUserCount(callback, onError) {
  return onSnapshot(
    collection(db, 'students'),
    (snapshot) => {
      const admins = snapshot.docs.filter((docSnap) => docSnap.data().role === 'admin').length;
      callback({
        total: snapshot.size,
        students: snapshot.size - admins,
        admins,
      });
    },
    onError,
  );
}

// How many times someone used the app with "Continue as Guest" (one
// document per guest visit; guests have no account).
export function subscribeToGuestCount(callback, onError) {
  return onSnapshot(
    collection(db, 'guests'),
    (snapshot) => callback(snapshot.size),
    onError,
  );
}

// What students chose as their type when registering in the app (the
// profile's userType).
export const userTypeLabels = {
  continuing: 'Continuing student',
  new: 'New student',
  transferee: 'Transferee',
  shiftee: 'Shiftee',
  cross_enrollee: 'Cross-enrollee',
  guest: 'Guest / visitor',
};

export async function getStudents() {
  const usersRef = collection(db, 'students');
  const q = query(usersRef, orderBy('createdAt', 'desc'));
  const snapshot = await getDocs(q);

  return snapshot.docs.map((docSnap) => ({
    id: docSnap.id,
    ...docSnap.data(),
  }));
}

export function subscribeToAdminStaff(callback, onError) {
  const usersRef = collection(db, 'students');
  const q = query(usersRef, orderBy('createdAt', 'desc'));

  return onSnapshot(
    q,
    (snapshot) => {
      callback(
        snapshot.docs
          .map((docSnap) => ({ id: docSnap.id, ...docSnap.data() }))
          .filter((user) => user.role === 'admin'),
      );
    },
    onError,
  );
}

export async function createStudentAccount({
  firstName,
  lastName,
  studentId,
  email,
  password,
}) {
  const normalizedEmail = email.trim().toLowerCase();
  const normalizedStudentId = studentId.trim();

  // Creating a user signs that user in on whichever app instance created it.
  // A throwaway instance keeps the admin's own session signed in.
  const creatorApp = initializeApp(firebaseConfig, `student-creator-${Date.now()}`);
  const creatorAuth = initializeAuth(creatorApp, { persistence: inMemoryPersistence });

  try {
    let userCredential;

    try {
      userCredential = await createUserWithEmailAndPassword(
        creatorAuth,
        normalizedEmail,
        password,
      );
    } catch (error) {
      if (error?.code === 'auth/email-already-in-use') {
        throw new Error(
          'This email already has a login account, possibly from a deleted student. '
            + 'Remove it in Firebase Console > Authentication, then try again.',
        );
      }

      throw error;
    }

    const user = userCredential.user;

    try {
      // Written as the new student, the same way the mobile app registers.
      await setDoc(
        doc(getFirestore(creatorApp), 'students', user.uid),
        {
          firstName: firstName.trim(),
          lastName: lastName.trim(),
          studentId: normalizedStudentId,
          email: normalizedEmail,
          role: 'student',
          createdAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        },
        { merge: true },
      );
    } catch (error) {
      // Don't leave a login behind that has no student profile.
      await user.delete().catch(() => undefined);
      throw error;
    }

    return user;
  } finally {
    await signOut(creatorAuth).catch(() => undefined);
    await deleteApp(creatorApp).catch(() => undefined);
  }
}

// The email is not editable: it is the student's login, and only a server
// with admin access can change another user's login email.
export async function updateStudentAccount(id, { firstName, lastName, studentId }) {
  const studentRef = doc(db, 'students', id);

  await updateDoc(studentRef, {
    firstName: firstName.trim(),
    lastName: lastName.trim(),
    studentId: studentId.trim(),
    updatedAt: serverTimestamp(),
  });
}

export async function deleteStudentAccount(id) {
  // The student's Firebase login can't be deleted from the browser, so record
  // the removal. The Firestore rules stop that login from recreating a
  // profile, and the mobile app refuses to sign in without one.
  await setDoc(doc(db, 'removedStudents', id), { removedAt: serverTimestamp() })
    .catch((error) => console.warn('Could not record the removed student:', error));

  const studentRef = doc(db, 'students', id);
  await deleteDoc(studentRef);
}

export async function resetStudentPassword(email) {
  const normalizedEmail = email.trim().toLowerCase();

  if (!normalizedEmail) {
    throw new Error('Student email is required to reset the password.');
  }

  await sendPasswordResetEmail(auth, normalizedEmail);
}

export async function createAdminAccount({ firstName, lastName, email, password }) {
  const normalizedEmail = email.trim().toLowerCase();

  try {
    const userCredential = await createUserWithEmailAndPassword(
      auth,
      normalizedEmail,
      password,
    );

    const uid = userCredential.user.uid;

    await setDoc(
      doc(db, 'students', uid),
      {
        email: normalizedEmail,
        role: 'admin',
        firstName: firstName.trim(),
        lastName: lastName.trim(),
        studentId: 'ADMIN',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      },
      { merge: true },
    );

    await markAdminSetupComplete();
    // The registration screen asks the new admin to sign in afterwards.
    await signOut(auth);

    return userCredential.user;
  } catch (error) {
    await signOut(auth).catch(() => undefined);

    const message = error?.message || 'Failed to create admin account.';

    if (message.includes('permission') || message.includes('Permission')) {
      throw new Error('Firestore permission denied. Deploy the Firestore rules first, then create the admin account again.');
    }

    throw new Error(message);
  }
}

export async function createAdminStaffAccount({ firstName, lastName, email }) {
  const currentUser = auth.currentUser;
  if (!currentUser || !(await isAdminUser(currentUser.uid))) {
    throw new Error('Only a signed-in admin can add admin staff.');
  }

  const normalizedEmail = email.trim().toLowerCase();
  const creatorApp = initializeApp(firebaseConfig, `admin-staff-creator-${Date.now()}`);
  const creatorAuth = initializeAuth(creatorApp, { persistence: inMemoryPersistence });

  try {
    let userCredential;
    try {
      userCredential = await createUserWithEmailAndPassword(
        creatorAuth,
        normalizedEmail,
        `${crypto.randomUUID()}Aa1!`,
      );
    } catch (error) {
      if (error?.code === 'auth/email-already-in-use') {
        throw new Error('An account already uses this email address.');
      }
      throw error;
    }

    const user = userCredential.user;
    try {
      await setDoc(doc(db, 'students', user.uid), {
        email: normalizedEmail,
        role: 'admin',
        firstName: firstName.trim(),
        lastName: lastName.trim(),
        studentId: 'ADMIN',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    } catch (error) {
      try {
        await user.delete();
      } catch (cleanupError) {
        throw new Error(
          `Could not save the admin profile (${error.message}). `
            + `The temporary login could not be removed (${cleanupError.message}).`,
        );
      }
      throw error;
    }

    try {
      await sendPasswordResetEmail(auth, normalizedEmail);
      return { user, invitationSent: true, invitationError: '' };
    } catch (error) {
      return {
        user,
        invitationSent: false,
        invitationError: error?.message || 'Password setup email could not be sent.',
      };
    }
  } finally {
    await signOut(creatorAuth).catch(() => undefined);
    await deleteApp(creatorApp);
  }
}

export async function removeAdminStaffAccount(id) {
  const currentUser = auth.currentUser;
  if (!currentUser || !(await isAdminUser(currentUser.uid))) {
    throw new Error('Only a signed-in admin can remove admin staff.');
  }
  if (currentUser.uid === id) {
    throw new Error('You cannot remove your own admin account.');
  }

  const admins = (await getStudents()).filter((user) => user.role === 'admin');
  if (admins.length <= 1) {
    throw new Error('At least one admin account must remain.');
  }
  if (!admins.some((admin) => admin.id === id)) {
    throw new Error('The selected account is not an active admin.');
  }

  const batch = writeBatch(db);
  batch.set(doc(db, 'removedStudents', id), { removedAt: serverTimestamp() });
  batch.delete(doc(db, 'students', id));
  await batch.commit();
}

// What an announcement is about; the mobile app shows each with its own icon
// and colour and lets students filter by it.
export const announcementTypes = [
  { value: 'enrollment', label: 'Enrollment' },
  { value: 'campus', label: 'Campus' },
  { value: 'system', label: 'System' },
];

export async function createAnnouncement({ title, message, type }) {
  const announcementRef = await addDoc(collection(db, 'announcements'), {
    title: title.trim(),
    message: message.trim(),
    type,
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });

  return announcementRef.id;
}

export async function updateAnnouncement(id, { title, message, type }) {
  const announcementRef = doc(db, 'announcements', id);

  await updateDoc(announcementRef, {
    title: title.trim(),
    message: message.trim(),
    type,
    updatedAt: serverTimestamp(),
  });
}

export async function deleteAnnouncement(id) {
  await deleteDoc(doc(db, 'announcements', id));
}

export function subscribeToAnnouncements(callback) {
  const announcementsRef = collection(db, 'announcements');
  const q = query(announcementsRef, orderBy('createdAt', 'desc'));

  return onSnapshot(q, (snapshot) => {
    const items = snapshot.docs.map((docSnap) => ({
      id: docSnap.id,
      ...docSnap.data(),
    }));

    callback(items);
  });
}

export function subscribeToAnnouncementCount(callback) {
  const announcementsRef = collection(db, 'announcements');

  return onSnapshot(announcementsRef, (snapshot) => {
    callback(snapshot.size);
  });
}

export function subscribeToFaqCount(callback) {
  const faqsRef = collection(db, 'faqs');

  return onSnapshot(faqsRef, (snapshot) => {
    callback(snapshot.size);
  });
}

export function subscribeToChatbotQueries(callback, onError) {
  const queriesRef = collection(db, 'chatbotQueries');

  return onSnapshot(
    queriesRef,
    (snapshot) => {
      callback(
        snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })),
      );
    },
    onError,
  );
}

export function subscribeToNavigationSearches(callback, onError) {
  const searchesRef = collection(db, 'navigationSearches');

  return onSnapshot(
    searchesRef,
    (snapshot) => {
      callback(
        snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })),
      );
    },
    onError,
  );
}

export function subscribeToFeedback(callback, onError) {
  const feedbackRef = collection(db, 'feedback');
  const q = query(feedbackRef, orderBy('createdAt', 'desc'));

  return onSnapshot(
    q,
    (snapshot) => {
      callback(
        snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })),
      );
    },
    onError,
  );
}

export async function getAnnouncements() {
  const announcementsRef = collection(db, 'announcements');
  const q = query(announcementsRef, orderBy('createdAt', 'desc'));
  const snapshot = await getDocs(q);

  return snapshot.docs.map((docSnap) => ({
    id: docSnap.id,
    ...docSnap.data(),
  }));
}

export async function createFaq({ question, answer }) {
  const faqRef = await addDoc(collection(db, 'faqs'), {
    question: question.trim(),
    answer: answer.trim(),
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  });

  return faqRef.id;
}

export async function getFaqs() {
  const faqsRef = collection(db, 'faqs');
  const q = query(faqsRef, orderBy('createdAt', 'desc'));
  const snapshot = await getDocs(q);

  return snapshot.docs.map((docSnap) => ({
    id: docSnap.id,
    ...docSnap.data(),
  }));
}

export async function updateFaq(id, { question, answer }) {
  const faqRef = doc(db, 'faqs', id);

  await updateDoc(faqRef, {
    question: question.trim(),
    answer: answer.trim(),
    updatedAt: serverTimestamp(),
  });
}

export async function deleteFaq(id) {
  await deleteDoc(doc(db, 'faqs', id));
}

export function subscribeToBlockedWords(callback, onError) {
  const blockedWordsRef = collection(db, 'blockedWords');
  const q = query(blockedWordsRef, orderBy('createdAt', 'desc'));

  return onSnapshot(
    q,
    (snapshot) => {
      callback(
        snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })),
      );
    },
    onError,
  );
}

export async function createBlockedWord({ word, language }) {
  const trimmedWord = word.trim();
  const normalizedWord = trimmedWord.toLowerCase();
  const allowedLanguages = ['English', 'Tagalog', 'Cebuano', 'Mixed / Other'];

  if (!normalizedWord || trimmedWord.length > 80) {
    throw new Error('Enter a word or phrase to block.');
  }
  if (!allowedLanguages.includes(language)) {
    throw new Error('Select a supported language.');
  }

  const existingWords = await getDocs(
    query(collection(db, 'blockedWords'), where('normalizedWord', '==', normalizedWord)),
  );
  if (!existingWords.empty) {
    throw new Error('That word or phrase is already in the blocked list.');
  }

  await addDoc(collection(db, 'blockedWords'), {
    word: trimmedWord,
    normalizedWord,
    language,
    createdAt: serverTimestamp(),
  });
}

export async function deleteBlockedWord(id) {
  await deleteDoc(doc(db, 'blockedWords', id));
}

// Stairs and elevator stops closed on the Map page, keyed by node id. The
// mobile app routes around them as soon as they change.
export function subscribeToMapClosures(callback, onError) {
  return onSnapshot(
    collection(db, 'mapClosures'),
    (snapshot) => {
      callback(
        snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })),
      );
    },
    onError,
  );
}

export async function closeMapStops(stops, reason = '') {
  const trimmedReason = reason.trim();
  if (trimmedReason.length > 200) {
    throw new Error('Keep the reason under 200 characters.');
  }

  const batch = writeBatch(db);
  for (const stop of stops) {
    batch.set(doc(db, 'mapClosures', stop.id), {
      name: stop.name,
      reason: trimmedReason,
      closedAt: serverTimestamp(),
    });
  }
  await batch.commit();
}

export async function reopenMapStops(stops) {
  const batch = writeBatch(db);
  for (const stop of stops) {
    batch.delete(doc(db, 'mapClosures', stop.id));
  }
  await batch.commit();
}

// Office hours and other details an admin changed for a place on the app's
// map, by place id. Places without a document show the app's bundled
// place_info.json.
export function subscribeToPlaceInfo(callback, onError) {
  return onSnapshot(
    collection(db, 'placeInfo'),
    (snapshot) => {
      callback(
        snapshot.docs.map((docSnap) => ({
          id: docSnap.id,
          ...docSnap.data(),
        })),
      );
    },
    onError,
  );
}

export async function savePlaceInfo(place, { days, hours, lunchBreak, contact, note }) {
  const clean = (text) => (text || '').trim();
  const openings = (hours || []).map(clean).filter(Boolean);
  if (openings.length > 6) {
    throw new Error('Write at most 6 office hours lines.');
  }
  if (openings.some((line) => line.length > 60)) {
    throw new Error('Keep each office hours line under 60 characters.');
  }
  const fields = {
    days: clean(days),
    lunch_break: clean(lunchBreak),
    contact: clean(contact),
    note: clean(note),
  };
  if (fields.days.length > 80 || fields.lunch_break.length > 60 || fields.contact.length > 120) {
    throw new Error('Days, lunch break or contact is too long.');
  }
  if (fields.note.length > 300) {
    throw new Error('Keep the note under 300 characters.');
  }

  await setDoc(doc(db, 'placeInfo', place.id), {
    name: place.name,
    hours: openings,
    ...fields,
    updatedAt: serverTimestamp(),
  });
}

// Back to the details bundled with the app.
export async function resetPlaceInfo(place) {
  await deleteDoc(doc(db, 'placeInfo', place.id));
}

// New names admins gave places, e.g. "CICS Dean Office" → "CCS Dean Office",
// as { placeId: name }. The app's map, place lists and chatbot show these
// instead of the names in campus_graph.json.
export function subscribeToPlaceNames(callback, onError) {
  return onSnapshot(
    collection(db, 'placeNames'),
    (snapshot) => {
      callback(
        Object.fromEntries(
          snapshot.docs
            .filter((docSnap) => typeof docSnap.data().name === 'string')
            .map((docSnap) => [docSnap.id, docSnap.data().name]),
        ),
      );
    },
    onError,
  );
}

export async function savePlaceName(place, name) {
  const cleanName = (name || '').trim().replace(/\s+/g, ' ');
  if (!cleanName) {
    throw new Error('Write a name, or use "Use original name" instead.');
  }
  if (cleanName.length > 120) {
    throw new Error('Keep the name under 120 characters.');
  }
  // Giving a place its original name back is the same as resetting it.
  if (cleanName === place.name) {
    await deleteDoc(doc(db, 'placeNames', place.id));
    return;
  }
  await setDoc(doc(db, 'placeNames', place.id), {
    name: cleanName,
    original: place.name,
    updatedAt: serverTimestamp(),
  });
}

// Back to the name in the app's campus_graph.json.
export async function resetPlaceName(place) {
  await deleteDoc(doc(db, 'placeNames', place.id));
}

// Rooms and offices an admin removed from the app's map because they don't
// exist, as { placeId: { name, removedAt } }. The app hides them on the map,
// in the place lists and from the chatbot; routes still pass through the
// spot, so directions to other places keep working.
export function subscribeToHiddenPlaces(callback, onError) {
  return onSnapshot(
    collection(db, 'hiddenPlaces'),
    (snapshot) => {
      callback(
        Object.fromEntries(
          snapshot.docs.map((docSnap) => [docSnap.id, docSnap.data()]),
        ),
      );
    },
    onError,
  );
}

// `shownName` is the name students saw, kept so the admin knows what was
// removed.
export async function hidePlace(place, shownName) {
  await setDoc(doc(db, 'hiddenPlaces', place.id), {
    name: (shownName || place.name).slice(0, 120),
    removedAt: serverTimestamp(),
  });
}

// Puts a removed place back on the map.
export async function restorePlace(place) {
  await deleteDoc(doc(db, 'hiddenPlaces', place.id));
}

// How many pictures one place can have.
export const MAX_PLACE_PICTURES = 5;

// The placeImages document for a place's picture number `slot` (1 to
// MAX_PLACE_PICTURES). Each picture is its own document, since one can be
// most of the 1 MB a document holds. Picture 1 is the place's own id, so
// pictures uploaded before there could be several still show first. The app
// reads the same ids.
export function placePictureId(placeId, slot) {
  return slot === 1 ? placeId : `${placeId}__${slot}`;
}

// The pictures an admin uploaded for one place, in order, as
// [{ slot, image, ... }]. Each is a shrunken JPEG kept as a data URL, since
// the project has no Cloud Storage on the free plan. Only the one place is
// downloaded, not every picture.
export function subscribeToPlaceImages(placeId, callback, onError) {
  const found = new Map();
  const report = () => callback(
    [...found.values()].sort((a, b) => a.slot - b.slot),
  );
  const unsubscribes = [];
  for (let slot = 1; slot <= MAX_PLACE_PICTURES; slot += 1) {
    unsubscribes.push(onSnapshot(
      doc(db, 'placeImages', placePictureId(placeId, slot)),
      (docSnap) => {
        if (docSnap.exists()) {
          found.set(slot, { slot, id: docSnap.id, ...docSnap.data() });
        } else {
          found.delete(slot);
        }
        report();
      },
      onError,
    ));
  }
  return () => unsubscribes.forEach((unsubscribe) => unsubscribe());
}

// The biggest data URL saved, well under Firestore's 1 MB per document.
export const MAX_PLACE_IMAGE_LENGTH = 700000;

export async function savePlaceImage(place, dataUrl, slot = 1) {
  if (!dataUrl.startsWith('data:image/jpeg;base64,')) {
    throw new Error('The picture must be a JPEG.');
  }
  if (dataUrl.length > MAX_PLACE_IMAGE_LENGTH) {
    throw new Error('The picture is too large, even after shrinking it.');
  }

  await setDoc(doc(db, 'placeImages', placePictureId(place.id, slot)), {
    name: place.name,
    image: dataUrl,
    updatedAt: serverTimestamp(),
  });
}

// Removes one uploaded picture. With none left, the app shows its own.
export async function removePlaceImage(place, slot = 1) {
  await deleteDoc(doc(db, 'placeImages', placePictureId(place.id, slot)));
}

export async function adminSignIn(email, password, rememberMe = true) {
  const normalizedEmail = email.trim().toLowerCase();

  try {
    await setPersistence(
      auth,
      rememberMe ? browserLocalPersistence : inMemoryPersistence,
    );

    const userCredential = await signInWithEmailAndPassword(
      auth,
      normalizedEmail,
      password,
    );

    const user = userCredential.user;
    const profileRef = doc(db, 'students', user.uid);
    const profileSnapshot = await getDoc(profileRef);

    if (!profileSnapshot.exists()) {
      await signOut(auth).catch(() => undefined);
      throw new Error('No admin profile was found in Firestore. Please create the admin account again.');
    }

    const profile = profileSnapshot.data();

    if (profile.role !== 'admin') {
      await signOut(auth).catch(() => undefined);
      throw new Error('This account does not have admin access.');
    }

    await markAdminSetupComplete();

    return user;
  } catch (error) {
    const message = error?.message || 'Admin sign in failed.';

    if (message.includes('permission') || message.includes('Permission')) {
      throw new Error('Firestore permission denied. Deploy the Firestore rules before trying to log in again.');
    }

    throw new Error(message);
  }
}

export function subscribeToAdminAuthState(callback) {
  return onAuthStateChanged(auth, callback);
}

export async function getCurrentAdminProfile() {
  const currentUser = auth.currentUser;

  if (!currentUser) {
    return buildAdminProfile();
  }

  const profileRef = doc(db, 'students', currentUser.uid);
  const profileSnapshot = await getDoc(profileRef);

  if (!profileSnapshot.exists()) {
    return buildAdminProfile({}, currentUser);
  }

  return buildAdminProfile(profileSnapshot.data(), currentUser);
}

export function subscribeToCurrentAdminProfile(callback, onError) {
  const currentUser = auth.currentUser;

  if (!currentUser) {
    callback(buildAdminProfile());
    return () => {};
  }

  return onSnapshot(
    doc(db, 'students', currentUser.uid),
    (profileSnapshot) => {
      callback(buildAdminProfile(profileSnapshot.data() || {}, currentUser));
    },
    onError,
  );
}

export async function updateCurrentAdminName({ firstName, lastName }) {
  const currentUser = auth.currentUser;

  if (!currentUser) {
    throw new Error('You must be signed in to update your profile.');
  }

  await updateDoc(doc(db, 'students', currentUser.uid), {
    firstName: firstName.trim(),
    lastName: lastName.trim(),
    updatedAt: serverTimestamp(),
  });
}

function buildAdminProfile(data = {}, currentUser = null) {
  const displayName = currentUser?.displayName || '';
  const [displayFirstName = 'Admin', ...displayLastName] = displayName.split(' ').filter(Boolean);

  return {
    firstName: data.firstName || displayFirstName,
    lastName: data.lastName || displayLastName.join(' ') || 'User',
    studentId: data.studentId || 'ADMIN',
    email: data.email || currentUser?.email || 'Not available',
    role: data.role || (currentUser ? 'not-admin' : 'admin'),
    photoUrl: data.photoUrl || currentUser?.photoURL || '',
  };
}

export { signOut as adminSignOut };
