import { initializeApp } from 'https://www.gstatic.com/firebasejs/11.9.1/firebase-app.js';
import {
  getAuth,
  GoogleAuthProvider,
  setPersistence,
  indexedDBLocalPersistence,
  browserLocalPersistence,
  signInWithCredential,
  signInWithPopup,
  signOut,
  onAuthStateChanged,
} from 'https://www.gstatic.com/firebasejs/11.9.1/firebase-auth.js';
import {
  getFirestore,
  collection,
  doc,
  getDoc,
  setDoc,
  updateDoc,
  deleteDoc,
  getDocs,
  query,
  where,
  onSnapshot,
  serverTimestamp,
} from 'https://www.gstatic.com/firebasejs/11.9.1/firebase-firestore.js';

const FIREBASE_CONFIG = {
  apiKey: 'AIzaSyBsru47hqQMywstW8KMxQkz3wfWXuEgDaw',
  authDomain: 'routemap-app-16898.firebaseapp.com',
  projectId: 'routemap-app-16898',
  messagingSenderId: '51118516994',
  appId: '1:51118516994:web:0c128a016f2c27bbbdb01b',
};
const GOOGLE_WEB_CLIENT_ID =
  '51118516994-iam9jhqlfuueeatl836slsn39n51s9eo.apps.googleusercontent.com';

const app = initializeApp(FIREBASE_CONFIG);
const auth = getAuth(app);
const db = getFirestore(app);

// Always keep the user signed in across tab closes, browser restarts, and PWAs.
const authPersistenceReady = setPersistence(auth, indexedDBLocalPersistence).catch(
  () => setPersistence(auth, browserLocalPersistence).catch(() => {})
);

// ---------- State ----------
const state = {
  user: null,
  username: null,
  routes: [],
  filterMode: 'all',
  filterQuery: '',
  settings: loadSettings(),
  recording: null, // { points, waypoints, startedAt, timerId, simId }
  navigation: null, // { route, turns, announcedIdx, isTemporary }
  userPos: { lat: 18.5204, lng: 73.8567 },
  userHeading: 0,
  renderHeading: 0,
  lastCompassAt: 0,
  compassListening: false,
  hasGpsFix: false,
  gpsAccuracy: null,
  lastGpsAt: 0,
  lastPanAt: 0,
  followUser: true,
  gpsWatchId: null,
  mapStyleIdx: 0,
  sessions: [],
  sessionsUnsub: null,
  routesUnsub: null,
  shareLinkUnsub: null,
  activeShareToken: null,
  peerMarkers: new Map(),
  meetupPoint: null,
};

function loadSettings() {
  try {
    const raw = localStorage.getItem('rm_web_settings_v1');
    if (raw) return JSON.parse(raw);
  } catch (_) {}
  return {
    voiceGuidanceEnabled: true,
    autoCacheRouteTiles: true,
    offRouteThresholdMeters: 25,
    defaultCloudSync: false,
  };
}

function saveSettings() {
  localStorage.setItem('rm_web_settings_v1', JSON.stringify(state.settings));
}

function ownerId() {
  return state.user && !state.user.isAnonymous ? state.user.uid : 'guest';
}

function routesStorageKey() {
  return `rm_routes_v1_${ownerId()}`;
}

function loadLocalRoutes() {
  try {
    const raw = localStorage.getItem(routesStorageKey());
    state.routes = raw ? JSON.parse(raw) : [];
  } catch (_) {
    state.routes = [];
  }
  renderRoutes();
}

function saveLocalRoutes() {
  localStorage.setItem(routesStorageKey(), JSON.stringify(state.routes));
}

// ---------- Geo Math ----------
function haversineMeters(a, b) {
  const R = 6371000;
  const dLat = ((b.lat - a.lat) * Math.PI) / 180;
  const dLng = ((b.lng - a.lng) * Math.PI) / 180;
  const lat1 = (a.lat * Math.PI) / 180;
  const lat2 = (b.lat * Math.PI) / 180;
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

function totalDistance(points) {
  let d = 0;
  for (let i = 1; i < points.length; i++) {
    d += haversineMeters(points[i - 1], points[i]);
  }
  return d;
}

function computeBearing(a, b) {
  const lat1 = (a.lat * Math.PI) / 180;
  const lat2 = (b.lat * Math.PI) / 180;
  const dLng = ((b.lng - a.lng) * Math.PI) / 180;
  const y = Math.sin(dLng) * Math.cos(lat2);
  const x =
    Math.cos(lat1) * Math.sin(lat2) -
    Math.sin(lat1) * Math.cos(lat2) * Math.cos(dLng);
  return ((Math.atan2(y, x) * 180) / Math.PI + 360) % 360;
}

function formatDist(m) {
  return m >= 1000 ? `${(m / 1000).toFixed(2)} km` : `${Math.round(m)} m`;
}

function formatDuration(sec) {
  const m = Math.floor(sec / 60);
  const s = Math.floor(sec % 60);
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

function speakCue(text) {
  if (!state.settings.voiceGuidanceEnabled || !('speechSynthesis' in window)) {
    return;
  }
  try {
    window.speechSynthesis.cancel();
    const u = new SpeechSynthesisUtterance(text);
    u.rate = 1.02;
    window.speechSynthesis.speak(u);
  } catch (_) {}
}

let toastTimer = null;
function showToast(msg) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.add('hidden'), 3200);
}

// ---------- Background Wake Lock & Live Notification Center ----------
let wakeLockSentinel = null;
let lastNotifAt = 0;

async function acquireWakeLock() {
  if (!('wakeLock' in navigator)) return;
  try {
    if (!wakeLockSentinel) {
      wakeLockSentinel = await navigator.wakeLock.request('screen');
      wakeLockSentinel.addEventListener('release', () => {
        wakeLockSentinel = null;
      });
    }
  } catch (_) {}
}

async function releaseWakeLock() {
  try {
    if (wakeLockSentinel) {
      await wakeLockSentinel.release();
      wakeLockSentinel = null;
    }
  } catch (_) {}
}

async function ensureNotificationPermission() {
  if (!('Notification' in window)) return false;
  if (Notification.permission === 'granted') return true;
  if (Notification.permission === 'denied') return false;
  try {
    const res = await Notification.requestPermission();
    return res === 'granted';
  } catch (_) {
    return false;
  }
}

async function updateLiveNotification(title, body, { force = false } = {}) {
  if (!('Notification' in window) || Notification.permission !== 'granted') return;
  const now = Date.now();
  if (!force && now - lastNotifAt < 4000) return;
  lastNotifAt = now;
  const opts = {
    body,
    icon: '/icons/Icon-192.png',
    badge: '/favicon.png',
    tag: 'routemap-live-session',
    renotify: false,
    silent: true,
    requireInteraction: true,
  };
  try {
    if ('serviceWorker' in navigator) {
      const reg = await navigator.serviceWorker.ready;
      await reg.showNotification(title, opts);
      return;
    }
    new Notification(title, opts);
  } catch (_) {}
}

async function closeLiveNotification() {
  try {
    if ('serviceWorker' in navigator) {
      const reg = await navigator.serviceWorker.ready;
      const list = await reg.getNotifications({ tag: 'routemap-live-session' });
      list.forEach((n) => n.close());
    }
  } catch (_) {}
}

document.addEventListener('visibilitychange', async () => {
  if (document.visibilityState === 'visible') {
    if (state.navigation || state.recording) {
      acquireWakeLock();
    }
    if (auth.currentUser && !auth.currentUser.isAnonymous) {
      auth.currentUser.getIdToken(false).catch(() => {});
    }
  }
});

// ---------- Google OAuth (PKCE on production, Popup on localhost) ----------
async function startGoogleSignIn() {
  await authPersistenceReady;
  const host = window.location.hostname;
  if (host === 'localhost' || host === '127.0.0.1') {
    const provider = new GoogleAuthProvider();
    provider.addScope('email');
    await signInWithPopup(auth, provider);
    return;
  }
  // PKCE top-level redirect (zero popups, zero hidden iframes, iOS Safari safe)
  const rand = new Uint8Array(32);
  window.crypto.getRandomValues(rand);
  const b64url = (bytes) =>
    btoa(String.fromCharCode(...bytes))
      .replace(/\+/g, '-')
      .replace(/\//g, '_')
      .replace(/=+$/, '');
  const verifier = b64url(rand);
  try {
    sessionStorage.setItem('rm_pkce_verifier', verifier);
    localStorage.setItem('rm_pkce_verifier', verifier);
  } catch (_) {}
  const digest = await window.crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(verifier)
  );
  const challenge = b64url(new Uint8Array(digest));
  const params = new URLSearchParams({
    client_id: GOOGLE_WEB_CLIENT_ID,
    redirect_uri: `${window.location.origin}/`,
    response_type: 'code',
    scope: 'openid email profile',
    code_challenge: challenge,
    code_challenge_method: 'S256',
    prompt: 'select_account',
  });
  window.location.assign(
    `https://accounts.google.com/o/oauth2/v2/auth?${params.toString()}`
  );
}

async function completePendingGoogleRedirect() {
  let raw = '';
  try {
    raw = sessionStorage.getItem('rm_oauth_query') || '';
  } catch (_) {}
  if (!raw && window.location.search.includes('code=')) {
    raw = window.location.search;
  }
  if (!raw) return;

  const params = new URLSearchParams(raw.startsWith('?') ? raw.slice(1) : raw);
  const err = params.get('error');
  if (err) {
    sessionStorage.removeItem('rm_oauth_query');
    showToast(`Google sign-in failed: ${params.get('error_description') || err}`);
    return;
  }
  const code = params.get('code');
  if (!code) return;

  const verifier =
    sessionStorage.getItem('rm_pkce_verifier') ||
    localStorage.getItem('rm_pkce_verifier');
  if (!verifier) {
    sessionStorage.removeItem('rm_oauth_query');
    showToast('Google sign-in session expired. Please try again.');
    return;
  }

  try {
    await authPersistenceReady;
    const resp = await fetch('/api/google-auth', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        code,
        code_verifier: verifier,
        redirect_uri: `${window.location.origin}/`,
      }),
    });
    const data = await resp.json();
    if (!resp.ok || !data.id_token) {
      throw new Error(data.error || `Token exchange failed (${resp.status})`);
    }
    const cred = GoogleAuthProvider.credential(data.id_token);
    await signInWithCredential(auth, cred);
    sessionStorage.removeItem('rm_oauth_query');
    sessionStorage.removeItem('rm_pkce_verifier');
    localStorage.removeItem('rm_pkce_verifier');
    document.getElementById('login-view').classList.add('hidden');
    document.getElementById('onboarding-view').classList.add('hidden');
    showToast(`Signed in as ${auth.currentUser?.email || 'Google user'}`);
  } catch (e) {
    sessionStorage.removeItem('rm_oauth_query');
    showToast(`Google sign-in error: ${e.message}`);
  }
}

// ---------- Cloud Firestore Sync (same schema as Flutter app) ----------
function sanitizeRouteForCloud(route, uid) {
  return JSON.parse(
    JSON.stringify({
      ...route,
      isCloudBackedUp: true,
      ownerId: uid,
    })
  );
}

async function syncWithCloud({ uploadAllLocal = false } = {}) {
  if (!state.user || state.user.isAnonymous) {
    showToast('Sign in with Google to sync routes across devices.');
    return;
  }
  try {
    const uid = state.user.uid;
    const colRef = collection(db, 'users', uid, 'routes');
    const snap = await getDocs(colRef);
    const byId = new Map();
    for (const r of state.routes) {
      byId.set(r.id, r);
    }
    const cloudIds = new Set();
    const deletedIds = loadDeletedRouteIds();
    for (const d of snap.docs) {
      const data = d.data();
      const rid = (data && data.id) || d.id;
      if (!data || !rid) continue;
      if (deletedIds.has(rid)) {
        try {
          await deleteDoc(doc(colRef, d.id));
        } catch (_) {}
        continue;
      }
      cloudIds.add(rid);
      byId.set(rid, { ...data, id: rid, cloudDocId: d.id, isCloudBackedUp: true });
    }

    let uploadedCount = 0;
    for (const r of state.routes) {
      const shouldUpload = uploadAllLocal || r.isCloudBackedUp || !cloudIds.has(r.id);
      if (shouldUpload && !cloudIds.has(r.id)) {
        const clean = sanitizeRouteForCloud(r, uid);
        await setDoc(doc(colRef, clean.id), clean);
        byId.set(clean.id, clean);
        uploadedCount++;
      } else if (uploadAllLocal && !r.isCloudBackedUp) {
        const clean = sanitizeRouteForCloud(r, uid);
        await setDoc(doc(colRef, clean.id), clean);
        byId.set(clean.id, clean);
        uploadedCount++;
      }
    }

    state.routes = Array.from(byId.values()).sort(
      (a, b) => new Date(b.createdAt) - new Date(a.createdAt)
    );
    saveLocalRoutes();
    renderRoutes();
    showToast(
      uploadedCount > 0
        ? `Synced ${state.routes.length} routes (${uploadedCount} uploaded)`
        : `Synced ${state.routes.length} routes`
    );
  } catch (e) {
    showToast(`Cloud sync offline: ${e.message}`);
  }
}

function deletedIdsStorageKey() {
  return `rm_deleted_routes_v1_${ownerId()}`;
}

function loadDeletedRouteIds() {
  try {
    const raw = localStorage.getItem(deletedIdsStorageKey());
    return new Set(raw ? JSON.parse(raw) : []);
  } catch (_) {
    return new Set();
  }
}

function saveDeletedRouteIds(set) {
  localStorage.setItem(deletedIdsStorageKey(), JSON.stringify(Array.from(set)));
}

function subscribeCloudRoutes() {
  if (state.routesUnsub) {
    state.routesUnsub();
    state.routesUnsub = null;
  }
  if (!state.user || state.user.isAnonymous) return;
  const colRef = collection(db, 'users', state.user.uid, 'routes');
  state.routesUnsub = onSnapshot(
    colRef,
    (snap) => {
      const deletedIds = loadDeletedRouteIds();
      const byId = new Map(state.routes.map((r) => [r.id, r]));
      let changed = false;

      for (const ch of snap.docChanges()) {
        const data = ch.doc.data();
        const rid = (data && data.id) || ch.doc.id;
        if (ch.type === 'removed') {
          if (byId.has(rid)) {
            byId.delete(rid);
            changed = true;
          }
          continue;
        }
        if (data && rid && !deletedIds.has(rid) && !byId.has(rid)) {
          byId.set(rid, { ...data, id: rid, cloudDocId: ch.doc.id, isCloudBackedUp: true });
          changed = true;
        }
      }

      if (changed) {
        state.routes = Array.from(byId.values()).sort(
          (a, b) => new Date(b.createdAt) - new Date(a.createdAt)
        );
        saveLocalRoutes();
        renderRoutes();
      }
    },
    () => {}
  );
}

async function uploadRouteToCloud(route) {
  if (!state.user || state.user.isAnonymous) return false;
  try {
    const clean = sanitizeRouteForCloud(route, state.user.uid);
    await setDoc(doc(db, 'users', state.user.uid, 'routes', clean.id), clean);
    return true;
  } catch (_) {
    return false;
  }
}

async function deleteRouteFromCloud(routeOrId) {
  const routeId = typeof routeOrId === 'string' ? routeOrId : routeOrId?.id;
  const cloudDocId = typeof routeOrId === 'object' ? routeOrId?.cloudDocId : null;
  if (!routeId) return;

  const deletedIds = loadDeletedRouteIds();
  deletedIds.add(routeId);
  saveDeletedRouteIds(deletedIds);

  if (!state.user || state.user.isAnonymous) return;
  try {
    const colRef = collection(db, 'users', state.user.uid, 'routes');
    await deleteDoc(doc(colRef, routeId));
    if (cloudDocId && cloudDocId !== routeId) {
      await deleteDoc(doc(colRef, cloudDocId));
    }
    const qSnap = await getDocs(query(colRef, where('id', '==', routeId)));
    for (const d of qSnap.docs) {
      await deleteDoc(doc(colRef, d.id));
    }
    deletedIds.delete(routeId);
    saveDeletedRouteIds(deletedIds);
  } catch (_) {
    // Keep routeId in deletedIds so it won't resurrect and gets cleaned up on next sync
  }
}

// ---------- Leaflet Map ----------
const map = L.map('map', { zoomControl: false, attributionControl: false }).setView(
  [state.userPos.lat, state.userPos.lng],
  16
);

const MAP_LAYERS = [
  { name: 'Street', url: 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', dark: false },
  { name: 'Dark', url: 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', dark: true },
  { name: 'Satellite', url: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', dark: false },
];

let tileLayer = L.tileLayer(MAP_LAYERS[0].url, { maxZoom: 19 }).addTo(map);

document.getElementById('map-layer-btn').onclick = () => {
  state.mapStyleIdx = (state.mapStyleIdx + 1) % MAP_LAYERS.length;
  const layerCfg = MAP_LAYERS[state.mapStyleIdx];
  map.removeLayer(tileLayer);
  tileLayer = L.tileLayer(layerCfg.url, { maxZoom: 19 }).addTo(map);
  document.getElementById('map').classList.toggle('dark-tiles', layerCfg.dark);
  showToast(`Map style: ${layerCfg.name}`);
};

function updateUserHeading(targetDeg, fromCompass = false) {
  if (typeof targetDeg !== 'number' || Number.isNaN(targetDeg)) return;
  const normalized = ((targetDeg % 360) + 360) % 360;
  const currentMod = ((state.renderHeading % 360) + 360) % 360;
  let delta = ((normalized - currentMod + 540) % 360) - 180;
  // Smooth magnetometer noise slightly while keeping phone rotation snappy
  if (fromCompass) {
    if (Math.abs(delta) < 1.2) return;
    delta *= 0.45;
  }
  state.renderHeading += delta;
  state.userHeading = ((state.renderHeading % 360) + 360) % 360;
}

function buildUserMarkerHtml() {
  const deg = Math.round(state.renderHeading || 0);
  if (state.navigation) {
    return `
      <div class="gm-loc-wrap">
        <div class="gm-loc-pulse"></div>
        <div class="gm-nav-puck" style="transform: rotate(${deg}deg)">
          <svg width="22" height="22" viewBox="0 0 24 24" fill="#0A84FF">
            <path d="M12 2L4.5 20.29l.71.71L12 18l6.79 3 .71-.71z"/>
          </svg>
        </div>
      </div>`;
  }
  return `
    <div class="gm-loc-wrap">
      <div class="gm-loc-pulse"></div>
      <div class="gm-heading-cone" style="transform: rotate(${deg}deg)"></div>
      <div class="gm-dot"></div>
    </div>`;
}

let lastMarkerMode = null;
const userMarker = L.marker([state.userPos.lat, state.userPos.lng], {
  icon: L.divIcon({
    className: '',
    html: buildUserMarkerHtml(),
    iconSize: [44, 44],
    iconAnchor: [22, 22],
  }),
  zIndexOffset: 1000,
  interactive: false,
}).addTo(map);

function formatCardinal(deg) {
  const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  const normalized = ((deg % 360) + 360) % 360;
  return dirs[Math.round(normalized / 45) % 8];
}

function refreshCompassWidget() {
  const dial = document.getElementById('compass-dial');
  const readout = document.getElementById('compass-readout');
  const heading = Math.round(state.userHeading || 0) % 360;
  if (dial) {
    dial.style.transform = `rotate(${-Math.round(state.renderHeading || 0)}deg)`;
  }
  if (readout) {
    readout.textContent = `${heading}° ${formatCardinal(heading)}`;
  }
}

function refreshUserMarker() {
  userMarker.setLatLng([state.userPos.lat, state.userPos.lng]);
  const isNav = Boolean(state.navigation);
  if (lastMarkerMode !== isNav) {
    lastMarkerMode = isNav;
    userMarker.setIcon(
      L.divIcon({
        className: '',
        html: buildUserMarkerHtml(),
        iconSize: [44, 44],
        iconAnchor: [22, 22],
      })
    );
  } else {
    const el = userMarker.getElement();
    if (el) {
      const rotatable = el.querySelector('.gm-nav-puck, .gm-heading-cone');
      if (rotatable) {
        rotatable.style.transform = `rotate(${Math.round(state.renderHeading || 0)}deg)`;
      }
    }
  }
  refreshCompassWidget();
}

map.on('dragstart', () => {
  state.followUser = false;
  document.getElementById('recenter-btn').classList.remove('following');
});

let recLine = null;
let recPinMarkers = [];
let stdLine = null;
let navLine = null;

function attachCompassListeners() {
  if (state.compassListening) return;
  state.compassListening = true;

  const handleOrientation = (ev) => {
    let heading = null;
    if (typeof ev.webkitCompassHeading === 'number' && !Number.isNaN(ev.webkitCompassHeading)) {
      heading = ev.webkitCompassHeading;
    } else if (typeof ev.alpha === 'number' && !Number.isNaN(ev.alpha)) {
      // Prefer absolute compass on Android; fallback to relative alpha if absolute isn't supported
      if (ev.type === 'deviceorientationabsolute' || ev.absolute === true || state.lastCompassAt === 0) {
        const screenAngle =
          (window.screen && window.screen.orientation && typeof window.screen.orientation.angle === 'number'
            ? window.screen.orientation.angle
            : typeof window.orientation === 'number'
              ? window.orientation
              : 0) || 0;
        heading = (360 - ev.alpha + screenAngle) % 360;
      }
    }
    if (heading !== null && !Number.isNaN(heading)) {
      state.lastCompassAt = Date.now();
      updateUserHeading(heading, true);
      refreshUserMarker();
    }
  };

  window.addEventListener('deviceorientationabsolute', handleOrientation, true);
  window.addEventListener('deviceorientation', handleOrientation, true);
}

function startCompassWatch() {
  if (!('DeviceOrientationEvent' in window)) return;

  // iOS 13+ Safari requires DeviceOrientationEvent.requestPermission() inside a user click gesture
  if (typeof DeviceOrientationEvent.requestPermission === 'function') {
    const onUserClick = async () => {
      try {
        const res = await DeviceOrientationEvent.requestPermission();
        if (res === 'granted') {
          document.removeEventListener('click', onUserClick, true);
          attachCompassListeners();
        } else if (res === 'denied') {
          document.removeEventListener('click', onUserClick, true);
        }
      } catch {
        // Keep listener so the next tap/click can request permission cleanly
      }
    };
    document.addEventListener('click', onUserClick, true);
    return;
  }

  attachCompassListeners();
}

document.getElementById('compass-btn')?.addEventListener('click', async () => {
  if (typeof DeviceOrientationEvent !== 'undefined' && typeof DeviceOrientationEvent.requestPermission === 'function' && !state.compassListening) {
    try {
      const res = await DeviceOrientationEvent.requestPermission();
      if (res === 'granted') {
        attachCompassListeners();
        showToast('Compass enabled');
        return;
      }
      showToast('Compass permission denied in Safari');
      return;
    } catch {
      // Fall through to heading readout
    }
  }
  const heading = Math.round(state.userHeading || 0) % 360;
  showToast(`Heading: ${heading}° ${formatCardinal(heading)}`);
});

function startGpsWatch() {
  if (!('geolocation' in navigator)) {
    document.getElementById('gps-status-text').textContent = 'GPS unavailable';
    return;
  }
  state.gpsWatchId = navigator.geolocation.watchPosition(
    (pos) => {
      const now = Date.now();
      const rawPos = { lat: pos.coords.latitude, lng: pos.coords.longitude };
      const accuracy = typeof pos.coords.accuracy === 'number' && !Number.isNaN(pos.coords.accuracy)
        ? pos.coords.accuracy
        : 15;

      // Reject wild cell-tower / multipath jumps once we already have a GPS fix
      if (state.hasGpsFix && accuracy > 45) return;
      if (!state.hasGpsFix && accuracy > 250) return;

      const rawMoved = state.hasGpsFix ? haversineMeters(state.userPos, rawPos) : 0;
      const dtSec = state.lastGpsAt ? Math.max(0.2, (now - state.lastGpsAt) / 1000) : 1;

      // Reject impossible teleport spikes (> 45 m/s ≈ 162 km/h)
      if (state.hasGpsFix && rawMoved > 45 && rawMoved / dtSec > 45) return;

      let nextPos = rawPos;
      if (state.hasGpsFix) {
        const speed = typeof pos.coords.speed === 'number' && !Number.isNaN(pos.coords.speed) ? pos.coords.speed : 0;
        const stationaryThreshold = Math.max(1.8, Math.min(6, accuracy * 0.2));
        if (rawMoved < stationaryThreshold && speed < 0.5) {
          // Suppress stationary GPS jitter; still refresh status & live timer
          state.lastGpsAt = now;
          state.gpsAccuracy = accuracy;
          document.getElementById('gps-status-text').textContent = 'Location live';
          return;
        }
        const alpha = accuracy <= 10 ? 1.0 : accuracy <= 25 ? 0.55 : 0.35;
        nextPos = {
          lat: state.userPos.lat + (rawPos.lat - state.userPos.lat) * alpha,
          lng: state.userPos.lng + (rawPos.lng - state.userPos.lng) * alpha,
        };
      }

      const moved = state.hasGpsFix ? haversineMeters(state.userPos, nextPos) : 0;
      const hasLiveCompass = now - state.lastCompassAt < 3000;
      if (!hasLiveCompass) {
        if (typeof pos.coords.heading === 'number' && !Number.isNaN(pos.coords.heading) && (pos.coords.speed || 0) > 0.6) {
          updateUserHeading(pos.coords.heading, false);
        } else if (state.hasGpsFix && moved >= 3) {
          updateUserHeading(computeBearing(state.userPos, nextPos), false);
        }
      }

      const isFirstFix = !state.hasGpsFix;
      state.hasGpsFix = true;
      state.gpsAccuracy = accuracy;
      state.lastGpsAt = now;
      state.userPos = nextPos;
      refreshUserMarker();
      document.getElementById('gps-status-text').textContent = 'Location live';

      if (state.followUser && (isFirstFix || (moved >= 1.5 && now - state.lastPanAt >= 800))) {
        state.lastPanAt = now;
        const targetZoom = state.navigation ? Math.max(map.getZoom(), 17) : map.getZoom();
        if (map.getZoom() !== targetZoom || isFirstFix) {
          map.setView([state.userPos.lat, state.userPos.lng], targetZoom, { animate: !isFirstFix });
        } else {
          map.panTo([state.userPos.lat, state.userPos.lng], { animate: true, duration: 0.45 });
        }
      }
      if (state.recording && !state.recording.simId) {
        appendRecordedPoint(state.userPos);
      }
      if (state.navigation) {
        updateNavigationProgress();
      }
      broadcastLiveLocation();
    },
    () => {
      document.getElementById('gps-status-text').textContent = 'Location off';
    },
    { enableHighAccuracy: true, maximumAge: 2000, timeout: 10000 }
  );
}

// ---------- Recording ----------
function startRecording({ simulate = false } = {}) {
  if (state.navigation) stopNavigation();
  if (recLine) map.removeLayer(recLine);
  recPinMarkers.forEach((m) => map.removeLayer(m));
  recPinMarkers = [];

  const startPt = { ...state.userPos, ts: Date.now() };
  state.recording = {
    points: [startPt],
    waypoints: [],
    startedAt: Date.now(),
    timerId: null,
    simId: null,
  };

  recLine = L.polyline([[startPt.lat, startPt.lng]], {
    color: '#FF5E2B',
    weight: 6,
  }).addTo(map);

  document.getElementById('recorder-idle-ui').classList.add('hidden');
  document.getElementById('recorder-active-ui').classList.remove('hidden');

  acquireWakeLock();
  ensureNotificationPermission().then((ok) => {
    if (ok) {
      updateLiveNotification(
        'RouteMap • Recording Shortcut',
        'Capturing your GPS path in the background',
        { force: true }
      );
    }
  });

  state.recording.timerId = setInterval(() => {
    if (!state.recording) return;
    const sec = (Date.now() - state.recording.startedAt) / 1000;
    document.getElementById('rec-timer').textContent = formatDuration(sec);
  }, 500);

  if (simulate) {
    let step = 0;
    state.recording.simId = setInterval(() => {
      if (!state.recording) return;
      step++;
      const last = state.recording.points[state.recording.points.length - 1];
      const angle = step < 6 ? 0.00018 : 0.00008;
      const next = {
        lat: last.lat + angle,
        lng: last.lng + (step >= 6 ? 0.00022 : 0.00005),
        ts: Date.now(),
      };
      updateUserHeading(computeBearing(state.userPos, next), false);
      state.userPos = { lat: next.lat, lng: next.lng };
      refreshUserMarker();
      if (state.followUser) {
        map.panTo([next.lat, next.lng]);
      }
      appendRecordedPoint(next);
    }, 900);
  }
}

function appendRecordedPoint(pt) {
  if (!state.recording) return;
  const pts = state.recording.points;
  const last = pts[pts.length - 1];
  const minStep = Math.max(5, Math.min(12, (state.gpsAccuracy || 10) * 0.4));
  if (last && haversineMeters(last, pt) < minStep) return;
  pts.push({ ...pt, ts: Date.now() });
  recLine.addLatLng([pt.lat, pt.lng]);
  const d = totalDistance(pts);
  document.getElementById('rec-dist').textContent = formatDist(d);
  document.getElementById('rec-pts').textContent = String(pts.length);
  const elapsed = Math.round((Date.now() - state.recording.startedAt) / 1000);
  updateLiveNotification(
    'RouteMap • Recording Shortcut',
    `${formatDist(d)} • ${formatDuration(elapsed)} • ${state.recording.waypoints.length} pins`
  );
}

function dropPin() {
  if (!state.recording) return;
  const label = window.prompt('Landmark pin label (e.g. Blue gate):', 'Shortcut turn');
  if (!label) return;
  const pin = {
    id: crypto.randomUUID(),
    lat: state.userPos.lat,
    lng: state.userPos.lng,
    label: label.trim(),
  };
  state.recording.waypoints.push(pin);
  const marker = L.circleMarker([pin.lat, pin.lng], {
    radius: 7,
    fillColor: '#FF5E2B',
    color: '#fff',
    weight: 2,
    fillOpacity: 1,
  })
    .bindTooltip(pin.label, { permanent: true, direction: 'top' })
    .addTo(map);
  recPinMarkers.push(marker);
  document.getElementById('rec-pins').textContent = String(
    state.recording.waypoints.length
  );
}

async function stopAndSaveRecording() {
  if (!state.recording) return;
  clearInterval(state.recording.timerId);
  clearInterval(state.recording.simId);
  const pts = state.recording.points;
  const pins = state.recording.waypoints;
  const elapsed = Math.round((Date.now() - state.recording.startedAt) / 1000);
  state.recording = null;

  document.getElementById('recorder-active-ui').classList.add('hidden');
  document.getElementById('recorder-idle-ui').classList.remove('hidden');
  releaseWakeLock();
  closeLiveNotification();

  if (pts.length < 2) {
    showToast('Move a bit farther to save a shortcut.');
    return;
  }

  const name = window.prompt('Name this shortcut:', 'My Shortcut');
  if (!name) return;

  const route = {
    id: crypto.randomUUID(),
    name: name.trim(),
    points: pts,
    waypoints: pins,
    distanceMeters: totalDistance(pts),
    durationSeconds: Math.max(1, elapsed),
    createdAt: new Date().toISOString(),
    isCloudBackedUp: state.settings.defaultCloudSync,
    ownerId: ownerId(),
  };

  state.routes.unshift(route);
  saveLocalRoutes();
  renderRoutes();

  if (route.isCloudBackedUp) {
    await uploadRouteToCloud(route);
  }
  showToast(`Saved "${route.name}"`);
  switchTab('routes');
}

function cancelRecording() {
  if (!state.recording) return;
  clearInterval(state.recording.timerId);
  clearInterval(state.recording.simId);
  state.recording = null;
  if (recLine) map.removeLayer(recLine);
  recPinMarkers.forEach((m) => map.removeLayer(m));
  recPinMarkers = [];
  document.getElementById('recorder-active-ui').classList.add('hidden');
  document.getElementById('recorder-idle-ui').classList.remove('hidden');
  releaseWakeLock();
  closeLiveNotification();
}

// ---------- Standard Destination Search (temporary, never saved) ----------
let searchDebounce = null;
const destInput = document.getElementById('dest-search-input');
const searchResultsEl = document.getElementById('search-results');

destInput.addEventListener('input', () => {
  const q = destInput.value.trim();
  document.getElementById('dest-clear-btn').classList.toggle('hidden', !q);
  clearTimeout(searchDebounce);
  if (q.length < 3) {
    searchResultsEl.classList.add('hidden');
    return;
  }
  searchDebounce = setTimeout(async () => {
    try {
      const resp = await fetch(
        `https://nominatim.openstreetmap.org/search?format=json&limit=5&q=${encodeURIComponent(q)}`
      );
      const items = await resp.json();
      searchResultsEl.innerHTML = '';
      if (!items.length) {
        searchResultsEl.classList.add('hidden');
        return;
      }
      items.forEach((item) => {
        const btn = document.createElement('button');
        btn.className = 'search-result-item';
        btn.textContent = item.display_name;
        btn.onclick = () => startStandardRoute(parseFloat(item.lat), parseFloat(item.lon), item.display_name);
        searchResultsEl.appendChild(btn);
      });
      searchResultsEl.classList.remove('hidden');
    } catch (_) {}
  }, 380);
});

document.getElementById('dest-clear-btn').onclick = () => {
  destInput.value = '';
  document.getElementById('dest-clear-btn').classList.add('hidden');
  searchResultsEl.classList.add('hidden');
  if (stdLine) {
    map.removeLayer(stdLine);
    stdLine = null;
  }
};

async function fetchOsrmRoute(from, to) {
  if (haversineMeters(from, to) < 25) {
    return [
      { lat: from.lat, lng: from.lng },
      { lat: to.lat, lng: to.lng },
    ];
  }
  const url = `https://router.project-osrm.org/route/v1/driving/${from.lng},${from.lat};${to.lng},${to.lat}?overview=full&geometries=geojson`;
  const resp = await fetch(url);
  if (!resp.ok) return null;
  const data = await resp.json();
  const coords = data.routes?.[0]?.geometry?.coordinates;
  if (!coords || !coords.length) return null;
  return coords.map(([lo, la]) => ({ lat: la, lng: lo }));
}

function findBestHybridShortcut(origin, dest, directDist) {
  let best = null;
  const maxAllowed = Math.max(directDist * 1.4, directDist + 1200);
  for (const route of state.routes || []) {
    if (!route.points || route.points.length < 2) continue;
    const scLen = totalDistance(route.points);
    if (scLen < 20) continue;

    const candidates = [route.points, [...route.points].reverse()];
    for (const pts of candidates) {
      const b = pts[0];
      const c = pts[pts.length - 1];
      const proxyTotal = haversineMeters(origin, b) + scLen + haversineMeters(c, dest);
      if (proxyTotal <= maxAllowed && (!best || proxyTotal < best.proxyTotal)) {
        best = { route, pts, b, c, scLen, proxyTotal };
      }
    }
  }
  return best;
}

async function startStandardRoute(lat, lng, label) {
  searchResultsEl.classList.add('hidden');
  const shortName = label.split(',')[0];
  destInput.value = shortName;
  const origin = { lat: state.userPos.lat, lng: state.userPos.lng };
  const dest = { lat, lng };
  try {
    const directPts = await fetchOsrmRoute(origin, dest);
    if (!directPts) {
      showToast('No road route found.');
      return;
    }
    if (stdLine) map.removeLayer(stdLine);
    stdLine = null;

    const directDist = totalDistance(directPts);
    const best = findBestHybridShortcut(origin, dest, directDist);
    if (best) {
      const [segAB, segCD] = await Promise.all([
        fetchOsrmRoute(origin, best.b),
        fetchOsrmRoute(best.c, dest),
      ]);
      if (segAB && segCD) {
        const hybridDist = totalDistance(segAB) + best.scLen + totalDistance(segCD);
        if (hybridDist <= Math.max(directDist * 1.45, directDist + 1500)) {
          const segments = [
            { kind: 'road', label: 'Road to shortcut', points: segAB },
            { kind: 'shortcut', label: best.route.name, points: best.pts },
            { kind: 'road', label: `Road to ${shortName}`, points: segCD },
          ];
          const combinedPts = [...segAB, ...best.pts, ...segCD];
          startNavigation(
            {
              id: 'temp-hybrid-route',
              name: shortName,
              points: combinedPts,
              waypoints: best.route.waypoints || [],
              segments,
            },
            { isTemporary: true }
          );
          showToast(`Navigating via "${best.route.name}" shortcut`);
          return;
        }
      }
    }

    startNavigation(
      {
        id: 'temp-road-route',
        name: shortName,
        points: directPts,
        waypoints: [],
      },
      { isTemporary: true }
    );
    showToast(`Navigating to ${shortName} (not saved)`);
  } catch (_) {
    showToast('Could not fetch road route.');
  }
}

// ---------- Turn-by-Turn Google Maps-Style Navigation ----------
function computeRouteTurns(pts) {
  const turns = [];
  if (!pts || pts.length < 3) return turns;
  for (let i = 1; i < pts.length - 1; i++) {
    const b1 = computeBearing(pts[i - 1], pts[i]);
    const b2 = computeBearing(pts[i], pts[i + 1]);
    let delta = ((b2 - b1 + 540) % 360) - 180;
    if (Math.abs(delta) >= 28) {
      let type = 'straight';
      let label = 'Continue straight';
      if (delta > 125 || delta < -125) {
        type = 'uturn';
        label = 'Make a U-turn';
      } else if (delta >= 50) {
        type = 'right';
        label = 'Turn right';
      } else if (delta >= 28) {
        type = 'slight-right';
        label = 'Keep right';
      } else if (delta <= -50) {
        type = 'left';
        label = 'Turn left';
      } else if (delta <= -28) {
        type = 'slight-left';
        label = 'Keep left';
      }
      turns.push({ index: i, type, label });
    }
  }
  return turns;
}

function setTurnArrowSvg(type) {
  const svg = document.getElementById('nav-turn-svg');
  if (!svg) return;
  const paths = {
    straight: '<line x1="12" y1="19" x2="12" y2="5"/><polyline points="5 12 12 5 19 12"/>',
    left: '<polyline points="9 14 4 9 9 4"/><path d="M20 20v-7a4 4 0 0 0-4-4H4"/>',
    right: '<polyline points="15 14 20 9 15 4"/><path d="M4 20v-7a4 4 0 0 1 4-4h12"/>',
    'slight-left': '<polyline points="7 12 7 5 14 5"/><line x1="17" y1="19" x2="7" y2="5"/>',
    'slight-right': '<polyline points="10 5 17 5 17 12"/><line x1="7" y1="19" x2="17" y2="5"/>',
    uturn: '<path d="M9 14l-4-4 4-4"/><path d="M5 10h8a4 4 0 0 1 0 8h-1"/>',
    arrive: '<polyline points="20 6 9 17 4 12"/>',
  };
  svg.innerHTML = paths[type] || paths.straight;
}

function startNavigation(route, { isTemporary = false } = {}) {
  switchTab('record');
  if (navLine) map.removeLayer(navLine);
  clearOffRouteLine();

  if (Array.isArray(route.segments) && route.segments.length) {
    const group = L.layerGroup();
    for (const seg of route.segments) {
      if (!seg.points || seg.points.length < 2) continue;
      const isShortcut = seg.kind === 'shortcut';
      L.polyline(
        seg.points.map((p) => [p.lat, p.lng]),
        {
          color: isShortcut ? '#FF5E2B' : '#0A84FF',
          weight: isShortcut ? 8 : 7,
          opacity: isShortcut ? 0.96 : 0.9,
        }
      ).addTo(group);
      if (isShortcut) {
        const startPt = seg.points[0];
        const endPt = seg.points[seg.points.length - 1];
        L.circleMarker([startPt.lat, startPt.lng], {
          radius: 6,
          color: '#FFFFFF',
          weight: 2,
          fillColor: '#FF5E2B',
          fillOpacity: 1,
        }).addTo(group);
        L.circleMarker([endPt.lat, endPt.lng], {
          radius: 6,
          color: '#FFFFFF',
          weight: 2,
          fillColor: '#0A84FF',
          fillOpacity: 1,
        }).addTo(group);
      }
    }
    navLine = group.addTo(map);
  } else {
    const latlngs = route.points.map((p) => [p.lat, p.lng]);
    navLine = L.polyline(latlngs, {
      color: isTemporary ? '#0A84FF' : '#FF5E2B',
      weight: 7,
      opacity: 0.92,
    }).addTo(map);
  }

  state.navigation = {
    route,
    turns: computeRouteTurns(route.points),
    announcedIdx: -1,
    isTemporary,
  };
  state.followUser = true;
  document.getElementById('recenter-btn').classList.add('following');
  refreshUserMarker();
  map.setView([state.userPos.lat, state.userPos.lng], 17, { animate: true });

  document.querySelector('.map-top-left').classList.add('hidden');
  document.querySelector('.map-top-bar').classList.add('nav-mode');
  document.getElementById('nav-top-banner').classList.remove('hidden');
  scheduleNavBannerCompact();
  document.getElementById('recorder-idle-ui').classList.add('hidden');
  document.getElementById('recorder-active-ui').classList.add('hidden');
  document.getElementById('nav-active-ui').classList.remove('hidden');

  speakCue(`Starting navigation to ${route.name}`);
  acquireWakeLock();
  ensureNotificationPermission().then((ok) => {
    if (ok) {
      updateLiveNotification(
        `RouteMap • ${route.name}`,
        'Live turn-by-turn navigation active',
        { force: true }
      );
    }
  });
  updateNavigationProgress();
}

function updateNavigationProgress() {
  if (!state.navigation) return;
  const { route, turns } = state.navigation;
  const pts = route.points;
  let minDist = Infinity;
  let closestIdx = 0;
  for (let i = 0; i < pts.length; i++) {
    const d = haversineMeters(state.userPos, pts[i]);
    if (d < minDist) {
      minDist = d;
      closestIdx = i;
    }
  }
  const remDist = totalDistance(pts.slice(closestIdx));
  const pct = Math.round(((closestIdx + 1) / pts.length) * 100);
  const offRoute = minDist > state.settings.offRouteThresholdMeters;
  const arrived = closestIdx >= pts.length - 1 && minDist <= 20;

  if (closestIdx + 1 < pts.length && !state.userHeading) {
    updateUserHeading(computeBearing(pts[closestIdx], pts[closestIdx + 1]), false);
    refreshUserMarker();
  }

  const nextTurn = turns.find((t) => t.index > closestIdx);
  const distToTurn = nextTurn
    ? totalDistance(pts.slice(closestIdx, nextTurn.index + 1))
    : remDist;

  const cueKey = arrived
    ? 'arrived'
    : offRoute
      ? 'offroute'
      : nextTurn
        ? `turn-${nextTurn.index}`
        : 'straight';
  if (state.navigation.lastBannerCueKey !== cueKey) {
    state.navigation.lastBannerCueKey = cueKey;
    scheduleNavBannerCompact();
  }

  const badgeEl = document.getElementById('nav-turn-badge');
  badgeEl.classList.remove('offroute', 'arrive');

  if (arrived) {
    badgeEl.classList.add('arrive');
    setTurnArrowSvg('arrive');
    document.getElementById('nav-banner-dist').textContent = 'Arrived';
    document.getElementById('nav-banner-inst').textContent = route.name;
  } else if (offRoute) {
    badgeEl.classList.add('offroute');
    setTurnArrowSvg('uturn');
    document.getElementById('nav-banner-dist').textContent = `${Math.round(minDist)} m off route`;
    const recDist = state.navigation.recovery?.distMeters;
    document.getElementById('nav-banner-inst').textContent = recDist
      ? `Shortest path to route start (${formatDist(recDist)})`
      : 'Finding shortest path to route start...';
    if (pts.length >= 2) {
      maybeUpdateOffRouteRecovery(state.userPos, pts[0], state.navigation);
    }
  } else if (nextTurn) {
    clearOffRouteLine();
    setTurnArrowSvg(nextTurn.type);
    document.getElementById('nav-banner-dist').textContent = `In ${formatDist(distToTurn)}`;
    document.getElementById('nav-banner-inst').textContent = nextTurn.label;
    if (distToTurn <= 35 && state.navigation.announcedIdx !== nextTurn.index) {
      state.navigation.announcedIdx = nextTurn.index;
      speakCue(`${nextTurn.label} in ${Math.round(distToTurn)} meters`);
    }
  } else {
    clearOffRouteLine();
    setTurnArrowSvg('straight');
    document.getElementById('nav-banner-dist').textContent = formatDist(remDist);
    document.getElementById('nav-banner-inst').textContent = `Continue to ${route.name}`;
  }

  document.getElementById('nav-cue-title').textContent = arrived
    ? 'Arrived at destination'
    : offRoute
      ? `Off route (${Math.round(minDist)} m)`
      : nextTurn
        ? `${nextTurn.label} in ${formatDist(distToTurn)}`
        : `Follow ${route.name}`;
  document.getElementById('nav-cue-sub').textContent = `${pts.length - closestIdx - 1} segments left`;
  document.getElementById('nav-rem-dist').textContent = formatDist(remDist);
  document.getElementById('nav-off-route').textContent = offRoute ? 'Off route' : 'On route';
  document.getElementById('nav-progress').textContent = `${pct}%`;

  const notifTitle = arrived
    ? `Arrived • ${route.name}`
    : offRoute
      ? `Off route (${Math.round(minDist)} m)`
      : nextTurn
        ? `${nextTurn.label} in ${formatDist(distToTurn)}`
        : `Continue • ${route.name}`;
  updateLiveNotification(
    `RouteMap • ${notifTitle}`,
    `${formatDist(remDist)} remaining • ${pct}%`
  );
}

let navBannerCompactTimer = null;

function scheduleNavBannerCompact() {
  const banner = document.getElementById('nav-top-banner');
  if (!banner) return;
  banner.classList.remove('compact');
  if (navBannerCompactTimer) clearTimeout(navBannerCompactTimer);
  navBannerCompactTimer = setTimeout(() => {
    if (state.navigation) {
      banner.classList.add('compact');
    }
  }, 5000);
}

document.getElementById('nav-top-banner')?.addEventListener('click', () => {
  const banner = document.getElementById('nav-top-banner');
  if (!banner || !state.navigation) return;
  if (banner.classList.contains('compact')) {
    scheduleNavBannerCompact();
  } else {
    if (navBannerCompactTimer) clearTimeout(navBannerCompactTimer);
    banner.classList.add('compact');
  }
});

let offRouteLine = null;

function clearOffRouteLine() {
  if (offRouteLine) {
    map.removeLayer(offRouteLine);
    offRouteLine = null;
  }
  if (state.navigation?.recovery) {
    state.navigation.recovery.distMeters = null;
  }
}

async function maybeUpdateOffRouteRecovery(origin, target, navSession) {
  if (!navSession) return;
  if (!navSession.recovery) {
    navSession.recovery = { lastAt: 0, lastOrigin: null, fetching: false, distMeters: null };
  }
  const rec = navSession.recovery;
  if (rec.fetching) return;
  const now = Date.now();
  const movedEnough = !rec.lastOrigin || haversineMeters(origin, rec.lastOrigin) >= 25;
  if (offRouteLine && (!movedEnough || now - rec.lastAt < 4000)) return;

  rec.fetching = true;
  rec.lastAt = now;
  rec.lastOrigin = { lat: origin.lat, lng: origin.lng };
  try {
    let recoveryPts = await fetchOsrmRoute(origin, target);
    if (!recoveryPts || recoveryPts.length < 2) {
      recoveryPts = [
        { lat: origin.lat, lng: origin.lng },
        { lat: target.lat, lng: target.lng },
      ];
    }
    if (state.navigation !== navSession) return;
    if (offRouteLine) map.removeLayer(offRouteLine);
    const group = L.layerGroup();
    L.polyline(
      recoveryPts.map((p) => [p.lat, p.lng]),
      {
        color: '#0A84FF',
        weight: 6,
        opacity: 0.94,
        dashArray: '10 8',
      }
    ).addTo(group);
    L.circleMarker([target.lat, target.lng], {
      radius: 7,
      color: '#FFFFFF',
      weight: 2.5,
      fillColor: '#0A84FF',
      fillOpacity: 1,
    })
      .bindTooltip('Route Start', { direction: 'top' })
      .addTo(group);
    offRouteLine = group.addTo(map);
    rec.distMeters = Math.round(totalDistance(recoveryPts));
    const instEl = document.getElementById('nav-banner-inst');
    if (instEl && state.navigation === navSession) {
      instEl.textContent = `Shortest path to route start (${formatDist(rec.distMeters)})`;
    }
  } catch {
    // Ignore transient errors
  } finally {
    rec.fetching = false;
  }
}

function stopNavigation() {
  state.navigation = null;
  if (navLine) {
    map.removeLayer(navLine);
    navLine = null;
  }
  clearOffRouteLine();
  if (navBannerCompactTimer) {
    clearTimeout(navBannerCompactTimer);
    navBannerCompactTimer = null;
  }
  document.getElementById('nav-top-banner')?.classList.remove('compact');
  refreshUserMarker();
  document.getElementById('nav-top-banner').classList.add('hidden');
  document.querySelector('.map-top-left').classList.remove('hidden');
  document.querySelector('.map-top-bar').classList.remove('nav-mode');
  document.getElementById('nav-active-ui').classList.add('hidden');
  document.getElementById('recorder-idle-ui').classList.remove('hidden');
  document.getElementById('record-sheet')?.classList.remove('collapsed');
  releaseWakeLock();
  closeLiveNotification();
}

// ---------- Routes Library UI ----------
function miniSvg(points) {
  if (!points || points.length < 2) return '';
  let minLat = Infinity, maxLat = -Infinity, minLng = Infinity, maxLng = -Infinity;
  for (const p of points) {
    if (p.lat < minLat) minLat = p.lat;
    if (p.lat > maxLat) maxLat = p.lat;
    if (p.lng < minLng) minLng = p.lng;
    if (p.lng > maxLng) maxLng = p.lng;
  }
  const dx = Math.max(1e-5, maxLng - minLng);
  const dy = Math.max(1e-5, maxLat - minLat);
  const coords = points
    .map((p) => {
      const x = 10 + ((p.lng - minLng) / dx) * 48;
      const y = 58 - ((p.lat - minLat) / dy) * 48;
      return `${x.toFixed(1)},${y.toFixed(1)}`;
    })
    .join(' ');
  return `<svg class="route-mini" viewBox="0 0 68 68"><polyline points="${coords}" fill="none" stroke="#FF5E2B" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
}

function renderRoutes() {
  const listEl = document.getElementById('routes-list');
  const q = state.filterQuery.toLowerCase();
  const filtered = state.routes.filter((r) => {
    if (state.filterMode === 'cloud' && !r.isCloudBackedUp) return false;
    if (q && !r.name.toLowerCase().includes(q)) return false;
    return true;
  });

  const totalDist = state.routes.reduce((s, r) => s + (r.distanceMeters || 0), 0);
  document.getElementById('routes-summary').textContent =
    `${state.routes.length} route${state.routes.length === 1 ? '' : 's'} • ${formatDist(totalDist)} mapped`;

  if (!filtered.length) {
    listEl.innerHTML = `
      <div class="routes-empty">
        <div class="empty-icon-box">
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M21 10c0 7-9 13-9 13s-9-6-9-13a9 9 0 0 1 18 0z"/><circle cx="12" cy="10" r="3"/></svg>
        </div>
        <div class="empty-title">No saved routes yet</div>
        <div class="empty-sub">Record a shortcut on the Record tab or import a GPX file to reuse it anytime.</div>
      </div>`;
    return;
  }

  listEl.innerHTML = '';
  for (const r of filtered) {
    const card = document.createElement('div');
    card.className = 'route-card';
    card.innerHTML = `
      <div class="route-card-top">
        ${miniSvg(r.points)}
        <div class="flex-1">
          <div class="route-name">${escapeHtml(r.name)}</div>
          <div class="route-meta">${formatDist(r.distanceMeters || 0)} • ${formatDuration(r.durationSeconds || 0)} • ${(r.waypoints || []).length} pins${r.isCloudBackedUp ? ' • Cloud' : ''}</div>
        </div>
      </div>
      <div class="route-actions">
        <button class="btn-primary flex-1" data-act="nav">Navigate</button>
        <button class="btn-secondary" data-act="share">Share</button>
        <button class="btn-secondary" data-act="map">${r.offlineMapCached ? 'Map Saved ✓' : 'Download Map'}</button>
        <button class="btn-secondary" data-act="rev">Reverse</button>
        <button class="btn-secondary" data-act="gpx">GPX</button>
        <button class="btn-danger-ghost" data-act="del">Delete</button>
      </div>
    `;
    card.querySelector('[data-act="nav"]').onclick = () => startNavigation(r);
    card.querySelector('[data-act="share"]').onclick = () => shareRoute(r);
    card.querySelector('[data-act="map"]').onclick = (e) => downloadRouteMap(r, e.currentTarget);
    card.querySelector('[data-act="gpx"]').onclick = () => exportRouteGpx(r);
    card.querySelector('[data-act="rev"]').onclick = () => {
      const reversed = {
        ...r,
        id: crypto.randomUUID(),
        name: `${r.name} (Reverse)`,
        points: [...r.points].reverse(),
        createdAt: new Date().toISOString(),
      };
      startNavigation(reversed);
    };
    card.querySelector('[data-act="del"]').onclick = async () => {
      state.routes = state.routes.filter((x) => x.id !== r.id);
      saveLocalRoutes();
      renderRoutes();
      await deleteRouteFromCloud(r);
      showToast(`Deleted "${r.name}"`);
    };
    listEl.appendChild(card);
  }
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function exportRouteGpx(route) {
  const trkpts = (route.points || [])
    .map((p) => `      <trkpt lat="${p.lat}" lon="${p.lng}"></trkpt>`)
    .join('\n');
  const gpx = `<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="RouteMap">\n  <trk><name>${escapeHtml(route.name)}</name><trkseg>\n${trkpts}\n  </trkseg></trk>\n</gpx>`;
  const blob = new Blob([gpx], { type: 'application/gpx+xml' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `${route.name.replace(/[^a-z0-9_-]+/gi, '_')}.gpx`;
  a.click();
  URL.revokeObjectURL(a.href);
}

function sampleRoutePoints(points, maxCount = 120) {
  if (!points || points.length <= maxCount) return points || [];
  const step = (points.length - 1) / (maxCount - 1);
  const out = [];
  for (let i = 0; i < maxCount; i++) {
    out.push(points[Math.round(i * step)]);
  }
  return out;
}

function encodeRouteToToken(route) {
  const payload = {
    n: route.name,
    p: sampleRoutePoints(route.points, 120).map((pt) => [
      Number(pt.lat.toFixed(5)),
      Number(pt.lng.toFixed(5)),
    ]),
  };
  const json = JSON.stringify(payload);
  const bytes = new TextEncoder().encode(json);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function shareRoute(route) {
  const token = encodeRouteToToken(route);
  const shareUrl = `${window.location.origin}/#route=${token}`;
  const summary = `Follow my RouteMap shortcut "${route.name}" (${formatDist(route.distanceMeters || 0)})`;
  if (navigator.share) {
    try {
      await navigator.share({
        title: `RouteMap • ${route.name}`,
        text: summary,
        url: shareUrl,
      });
      return;
    } catch (err) {
      if (err && err.name === 'AbortError') return;
    }
  }
  try {
    await navigator.clipboard.writeText(shareUrl);
    showToast('Route share link copied!');
  } catch {
    prompt('Copy this route share link:', shareUrl);
  }
}

function importSharedRouteFromUrl() {
  const hash = window.location.hash || '';
  if (!hash.startsWith('#route=')) return;
  try {
    let b64 = hash.slice(7).replace(/-/g, '+').replace(/_/g, '/');
    while (b64.length % 4) b64 += '=';
    const bin = atob(b64);
    const bytes = Uint8Array.from(bin, (c) => c.charCodeAt(0));
    const data = JSON.parse(new TextDecoder().decode(bytes));
    if (!data || !Array.isArray(data.p) || data.p.length < 2) return;
    const pts = data.p.map(([lat, lng]) => ({ lat: Number(lat), lng: Number(lng) }));
    const name = String(data.n || 'Shared Shortcut');
    const exists = state.routes.some(
      (r) =>
        r.name === name &&
        r.points?.length >= 2 &&
        haversineMeters(r.points[0], pts[0]) < 15 &&
        haversineMeters(r.points[r.points.length - 1], pts[pts.length - 1]) < 15
    );
    if (!exists) {
      const route = {
        id: crypto.randomUUID(),
        name,
        points: pts,
        waypoints: [],
        distanceMeters: Math.round(totalDistance(pts)),
        durationSeconds: 0,
        createdAt: new Date().toISOString(),
        isCloudBackedUp: false,
      };
      state.routes.unshift(route);
      saveLocalRoutes();
      renderRoutes();
    }
    history.replaceState(null, '', window.location.pathname + window.location.search);
    switchTab('routes');
    showToast(`Imported shared route: ${name}`);
  } catch {
    // Ignore malformed shared route hash
  }
}

function latLngToTile(lat, lng, zoom) {
  const n = 2 ** zoom;
  const x = Math.floor(((lng + 180) / 360) * n);
  const latRad = (lat * Math.PI) / 180;
  const y = Math.floor(((1 - Math.log(Math.tan(latRad) + 1 / Math.cos(latRad)) / Math.PI) / 2) * n);
  return { x: Math.max(0, Math.min(n - 1, x)), y: Math.max(0, Math.min(n - 1, y)) };
}

async function downloadRouteMap(route, btnEl) {
  if (!('caches' in window)) {
    showToast('Offline map cache unavailable in this browser');
    return;
  }
  const pts = route.points || [];
  if (pts.length < 2) return;

  let minLat = Infinity, maxLat = -Infinity, minLng = Infinity, maxLng = -Infinity;
  for (const p of pts) {
    if (p.lat < minLat) minLat = p.lat;
    if (p.lat > maxLat) maxLat = p.lat;
    if (p.lng < minLng) minLng = p.lng;
    if (p.lng > maxLng) maxLng = p.lng;
  }

  const urls = [];
  const zooms = [14, 15, 16, 17];
  for (const z of zooms) {
    const tl = latLngToTile(maxLat, minLng, z);
    const br = latLngToTile(minLat, maxLng, z);
    const pad = z <= 15 ? 1 : 0;
    for (let x = tl.x - pad; x <= br.x + pad; x++) {
      for (let y = tl.y - pad; y <= br.y + pad; y++) {
        if (x < 0 || y < 0 || x >= 2 ** z || y >= 2 ** z) continue;
        urls.push(`https://a.tile.openstreetmap.org/${z}/${x}/${y}.png`);
        if (urls.length >= 100) break;
      }
      if (urls.length >= 100) break;
    }
    if (urls.length >= 100) break;
  }

  btnEl.disabled = true;
  const cache = await caches.open('routemap-tiles-v1');
  let done = 0;
  let fetched = 0;
  const batchSize = 6;

  for (let i = 0; i < urls.length; i += batchSize) {
    const batch = urls.slice(i, i + batchSize);
    await Promise.all(
      batch.map(async (u) => {
        try {
          const hit = await cache.match(u);
          if (!hit) {
            const resp = await fetch(u, { mode: 'cors' });
            if (resp.ok) {
              await cache.put(u, resp.clone());
              fetched++;
            }
          }
        } catch {
          // Ignore individual tile fetch errors
        } finally {
          done++;
        }
      })
    );
    btnEl.textContent = `${done}/${urls.length}`;
  }

  route.offlineMapCached = true;
  saveLocalRoutes();
  btnEl.disabled = false;
  btnEl.textContent = 'Map Saved ✓';
  await refreshTileCacheCount();
  showToast(
    fetched > 0
      ? `Downloaded ${fetched} map tiles for offline use`
      : `All ${urls.length} map tiles already cached`
  );
}

// ---------- Unique @username & Mutual Live Location Sharing ----------
async function loadMyUsername() {
  if (!state.user || state.user.isAnonymous) {
    state.username = null;
    return;
  }
  try {
    const snap = await getDoc(doc(db, 'user_profiles', state.user.uid));
    state.username = snap.data()?.username || null;
  } catch (_) {
    state.username = null;
  }
  renderAccountCard();
}

async function promptSetUsername() {
  if (!state.user || state.user.isAnonymous) {
    showToast('Sign in with Google first to set a @username.');
    return;
  }
  const raw = window.prompt(
    'Choose a unique @username (3-20 lowercase letters, numbers, or _):',
    state.username || ''
  );
  if (!raw) return;
  const clean = raw.trim().toLowerCase().replace(/^@/, '');
  if (!/^[a-z0-9_]{3,20}$/.test(clean)) {
    showToast('Use 3–20 lowercase letters, numbers, or underscores.');
    return;
  }
  try {
    const existing = await getDoc(doc(db, 'usernames', clean));
    if (existing.exists() && existing.data()?.uid !== state.user.uid) {
      showToast(`@${clean} is already taken.`);
      return;
    }
    await setDoc(doc(db, 'usernames', clean), {
      uid: state.user.uid,
      email: state.user.email || '',
      updatedAt: serverTimestamp(),
    });
    await setDoc(
      doc(db, 'user_profiles', state.user.uid),
      {
        uid: state.user.uid,
        username: clean,
        email: (state.user.email || '').toLowerCase(),
        displayName: state.user.displayName || clean,
        updatedAt: serverTimestamp(),
      },
      { merge: true }
    );
    state.username = clean;
    renderAccountCard();
    showToast(`Username set to @${clean}`);
  } catch (e) {
    showToast(`Could not save username: ${e.message}`);
  }
}

function subscribeLiveSessions() {
  if (state.sessionsUnsub) {
    state.sessionsUnsub();
    state.sessionsUnsub = null;
  }
  if (!state.user || state.user.isAnonymous) {
    state.sessions = [];
    renderLiveSessions();
    updatePeerMarkers();
    return;
  }
  const uid = state.user.uid;
  let fromDocs = [];
  let toDocs = [];
  const emit = () => {
    const byId = new Map();
    for (const s of [...fromDocs, ...toDocs]) {
      if (s.status !== 'ended' && s.status !== 'declined') {
        byId.set(s.id, s);
      }
    }
    state.sessions = Array.from(byId.values()).sort(
      (a, b) => (b.updatedAtMs || 0) - (a.updatedAtMs || 0)
    );
    renderLiveSessions();
    updatePeerMarkers();
  };
  const unsub1 = onSnapshot(
    query(collection(db, 'live_location_sessions'), where('fromUid', '==', uid)),
    (snap) => {
      fromDocs = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
      emit();
    }
  );
  const unsub2 = onSnapshot(
    query(collection(db, 'live_location_sessions'), where('toUid', '==', uid)),
    (snap) => {
      toDocs = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
      emit();
    }
  );
  state.sessionsUnsub = () => {
    unsub1();
    unsub2();
  };
}

async function broadcastLiveLocation() {
  if (state.activeShareToken && state.user && !state.user.isAnonymous) {
    try {
      await setDoc(
        doc(db, 'live_share_links', state.activeShareToken),
        {
          ownerUid: state.user.uid,
          latitude: state.userPos.lat,
          longitude: state.userPos.lng,
          lat: state.userPos.lat,
          lng: state.userPos.lng,
          name: state.username ? `@${state.username}` : (state.user?.displayName || 'Friend'),
          active: true,
          updatedAtMs: Date.now(),
        },
        { merge: true }
      );
    } catch (_) {}
  }
  if (!state.user || state.user.isAnonymous) return;
  for (const s of state.sessions) {
    if (s.status !== 'accepted') continue;
    const isFrom = s.fromUid === state.user.uid;
    const shouldShare = isFrom ? s.fromSharing : s.toSharing;
    if (!shouldShare) continue;
    const field = isFrom ? 'fromLocation' : 'toLocation';
    try {
      await updateDoc(doc(db, 'live_location_sessions', s.id), {
        [field]: {
          latitude: state.userPos.lat,
          longitude: state.userPos.lng,
          updatedAtMs: Date.now(),
        },
        updatedAtMs: Date.now(),
      });
    } catch (_) {}
  }
}

function updatePeerMarkers() {
  const activeIds = new Set();
  const uid = state.user?.uid;
  if (uid) {
    for (const s of state.sessions) {
      if (s.status !== 'accepted') continue;
      const isFrom = s.fromUid === uid;
      const peerSharing = isFrom ? s.toSharing : s.fromSharing;
      const loc = isFrom ? s.toLocation : s.fromLocation;
      if (!peerSharing || !loc || loc.latitude == null || loc.longitude == null) continue;
      const peerLabel = isFrom ? (s.toName || s.toEmail || 'Friend') : (s.fromName || s.fromEmail || 'Friend');
      activeIds.add(s.id);
      if (state.peerMarkers.has(s.id)) {
        state.peerMarkers.get(s.id).setLatLng([loc.latitude, loc.longitude]);
      } else {
        const m = L.circleMarker([loc.latitude, loc.longitude], {
          radius: 9,
          fillColor: '#30D158',
          color: '#FFFFFF',
          weight: 3,
          fillOpacity: 1,
        }).bindTooltip(peerLabel, { permanent: true, direction: 'top' }).addTo(map);
        state.peerMarkers.set(s.id, m);
      }
    }
  }
  for (const [id, marker] of state.peerMarkers.entries()) {
    if (!activeIds.has(id) && id !== 'shared_link') {
      map.removeLayer(marker);
      state.peerMarkers.delete(id);
    }
  }
  updateMeetupSectionStatus();
}

let meetupMarker = null;
let meetupLines = null;

function collectLiveParticipants() {
  const participants = [{ label: 'You', lat: state.userPos.lat, lng: state.userPos.lng }];
  for (const [, marker] of state.peerMarkers.entries()) {
    const ll = marker.getLatLng();
    const tip = marker.getTooltip()?.getContent() || 'Friend';
    participants.push({ label: String(tip), lat: ll.lat, lng: ll.lng });
  }
  return participants;
}

function updateMeetupSectionStatus() {
  const sub = document.getElementById('meetup-status-sub');
  if (!sub) return;
  const count = collectLiveParticipants().length;
  sub.textContent =
    count >= 2
      ? `${count} people live — ready to find closest meetup spot`
      : 'Share with 1+ friend to find the closest meetup spot';
}

function computeGeometricMedian(points) {
  if (!points || !points.length) return null;
  if (points.length === 1) return { lat: points[0].lat, lng: points[0].lng };

  let cur = {
    lat: points.reduce((s, p) => s + p.lat, 0) / points.length,
    lng: points.reduce((s, p) => s + p.lng, 0) / points.length,
  };
  const cosLat = Math.cos((cur.lat * Math.PI) / 180) || 1;

  for (let iter = 0; iter < 30; iter++) {
    let numLat = 0;
    let numLng = 0;
    let den = 0;
    let exactMatch = null;
    for (const p of points) {
      const dx = (p.lng - cur.lng) * cosLat;
      const dy = p.lat - cur.lat;
      const dist = Math.hypot(dx, dy);
      if (dist < 1e-7) {
        exactMatch = p;
        break;
      }
      const w = 1 / dist;
      numLat += p.lat * w;
      numLng += p.lng * w;
      den += w;
    }
    if (exactMatch) {
      cur = { lat: exactMatch.lat, lng: exactMatch.lng };
      break;
    }
    if (den > 0) {
      const next = { lat: numLat / den, lng: numLng / den };
      if (haversineMeters(cur, next) < 0.5) {
        cur = next;
        break;
      }
      cur = next;
    }
  }
  return cur;
}

function clearMeetupPoint() {
  if (meetupMarker) {
    map.removeLayer(meetupMarker);
    meetupMarker = null;
  }
  if (meetupLines) {
    map.removeLayer(meetupLines);
    meetupLines = null;
  }
  state.meetupPoint = null;
  document.getElementById('meetup-result')?.classList.add('hidden');
}

async function findClosestMeetupPoint() {
  const participants = collectLiveParticipants();
  if (participants.length < 2) {
    showToast('Need at least 2 people sharing live location');
    return;
  }
  const btn = document.getElementById('find-meetup-btn');
  if (btn) {
    btn.disabled = true;
    btn.textContent = 'Finding...';
  }
  try {
    let spot = computeGeometricMedian(participants);
    let placeName = 'Meetup Point';

    try {
      const nearResp = await fetch(
        `https://router.project-osrm.org/nearest/v1/driving/${spot.lng},${spot.lat}`
      );
      if (nearResp.ok) {
        const nearData = await nearResp.json();
        const wp = nearData.waypoints?.[0];
        if (wp?.location?.length === 2) {
          spot = { lat: wp.location[1], lng: wp.location[0] };
          if (wp.name) placeName = wp.name;
        }
      }
    } catch {}

    try {
      const revResp = await fetch(
        `https://nominatim.openstreetmap.org/reverse?lat=${spot.lat}&lon=${spot.lng}&format=json`
      );
      if (revResp.ok) {
        const revData = await revResp.json();
        if (revData?.display_name) {
          placeName = revData.display_name.split(',')[0].trim() || placeName;
        }
      }
    } catch {}

    clearMeetupPoint();
    meetupMarker = L.circleMarker([spot.lat, spot.lng], {
      radius: 10,
      fillColor: '#AF52DE',
      color: '#FFFFFF',
      weight: 3,
      fillOpacity: 1,
    })
      .bindTooltip(`Meetup: ${placeName}`, { permanent: true, direction: 'top' })
      .addTo(map);

    const linesGroup = L.layerGroup();
    const bounds = [[spot.lat, spot.lng]];
    const summaries = [];
    for (const p of participants) {
      bounds.push([p.lat, p.lng]);
      const d = haversineMeters(p, spot);
      summaries.push(`${p.label}: ${formatDist(d)}`);
      L.polyline(
        [
          [p.lat, p.lng],
          [spot.lat, spot.lng],
        ],
        {
          color: '#AF52DE',
          weight: 2.5,
          opacity: 0.75,
          dashArray: '6 6',
        }
      ).addTo(linesGroup);
    }
    meetupLines = linesGroup.addTo(map);
    map.fitBounds(bounds, { padding: [60, 60] });

    state.meetupPoint = { ...spot, name: placeName };
    document.getElementById('meetup-place-name').textContent = `Meetup: ${placeName}`;
    document.getElementById('meetup-dist-summary').textContent = summaries.join(' • ');
    document.getElementById('meetup-result').classList.remove('hidden');
    showToast(`Closest meetup: ${placeName}`);
  } finally {
    if (btn) {
      btn.disabled = false;
      btn.textContent = 'Find Meetup';
    }
  }
}

function watchSharedLinkIfPresent() {
  const token = new URLSearchParams(window.location.search).get('share');
  if (!token) return;
  if (state.shareLinkUnsub) state.shareLinkUnsub();
  state.shareLinkUnsub = onSnapshot(doc(db, 'live_share_links', token), (snap) => {
    const d = snap.data();
    const lat = d?.latitude ?? d?.lat;
    const lng = d?.longitude ?? d?.lng;
    if (!d || lat == null || lng == null) return;
    const label = d.name || 'Live Friend';
    if (state.peerMarkers.has('shared_link')) {
      state.peerMarkers.get('shared_link').setLatLng([lat, lng]);
    } else {
      const m = L.circleMarker([lat, lng], {
        radius: 9,
        fillColor: '#30D158',
        color: '#FFFFFF',
        weight: 3,
        fillOpacity: 1,
      }).bindTooltip(label, { permanent: true, direction: 'top' }).addTo(map);
      state.peerMarkers.set('shared_link', m);
      map.setView([lat, lng], 16);
    }
    updateMeetupSectionStatus();
  });
}

function renderLiveSessions() {
  const listEl = document.getElementById('friends-sessions-list');
  if (!listEl) return;
  if (!state.user || state.user.isAnonymous) {
    listEl.innerHTML = `<div class="route-meta">Sign in with Google to send or accept mutual live location requests, or tap <strong>Share link</strong>.</div>`;
    return;
  }
  if (!state.sessions.length) {
    listEl.innerHTML = `<div class="route-meta">No active or pending live location requests yet.</div>`;
    return;
  }
  listEl.innerHTML = '';
  for (const s of state.sessions) {
    const isFrom = s.fromUid === state.user.uid;
    const peer = isFrom ? (s.toName || s.toEmail || 'Friend') : (s.fromName || s.fromEmail || 'Friend');
    const row = document.createElement('div');
    row.className = 'session-card';
    row.innerHTML = `
      <div>
        <div class="row-title">${escapeHtml(peer)}</div>
        <div class="row-sub">${s.status === 'accepted' ? (s.fromSharing && s.toSharing ? 'Mutual live' : 'Live') : (isFrom ? 'Pending approval' : 'Incoming request')}</div>
      </div>
      <div class="header-actions" data-slot="btns"></div>
    `;
    const slot = row.querySelector('[data-slot="btns"]');
    if (s.status === 'pending' && !isFrom) {
      const acc = document.createElement('button');
      acc.className = 'btn-chip';
      acc.style.color = '#30D158';
      acc.textContent = 'Accept';
      acc.onclick = async () => {
        await updateDoc(doc(db, 'live_location_sessions', s.id), {
          status: 'accepted',
          toSharing: true,
          updatedAtMs: Date.now(),
        });
        broadcastLiveLocation();
      };
      slot.appendChild(acc);
    }
    const stop = document.createElement('button');
    stop.className = 'btn-chip';
    stop.style.color = '#FF453A';
    stop.textContent = s.status === 'accepted' ? 'Stop' : 'Remove';
    stop.onclick = async () => {
      await deleteDoc(doc(db, 'live_location_sessions', s.id));
    };
    slot.appendChild(stop);
    listEl.appendChild(row);
  }
}

const friendsModalEl = document.getElementById('friends-modal');
function closeFriendsModal() {
  if (friendsModalEl.classList.contains('hidden')) return;
  friendsModalEl.classList.add('closing');
  setTimeout(() => {
    friendsModalEl.classList.add('hidden');
    friendsModalEl.classList.remove('closing');
  }, 210);
}

document.getElementById('friends-btn').onclick = () => {
  friendsModalEl.classList.remove('hidden', 'closing');
  renderLiveSessions();
  updateMeetupSectionStatus();
};
document.getElementById('find-meetup-btn').onclick = findClosestMeetupPoint;
document.getElementById('meetup-clear-btn').onclick = clearMeetupPoint;
document.getElementById('meetup-nav-btn').onclick = () => {
  if (!state.meetupPoint) return;
  const { lat, lng, name } = state.meetupPoint;
  closeFriendsModal();
  startStandardRoute(lat, lng, name);
};
friendsModalEl.addEventListener('click', (e) => {
  if (e.target === friendsModalEl) closeFriendsModal();
});

// Mobile swipe-down gesture on the Live location sharing sheet
const friendsSheetEl = friendsModalEl.querySelector('.modal-sheet');
let sheetTouchStartY = null;
friendsSheetEl.addEventListener('touchstart', (e) => {
  if (friendsSheetEl.scrollTop <= 0) {
    sheetTouchStartY = e.touches[0].clientY;
  }
}, { passive: true });
friendsSheetEl.addEventListener('touchmove', (e) => {
  if (sheetTouchStartY === null) return;
  const dy = e.touches[0].clientY - sheetTouchStartY;
  if (dy > 0) {
    friendsSheetEl.style.transform = `translateY(${Math.min(dy, 220)}px)`;
  }
}, { passive: true });
friendsSheetEl.addEventListener('touchend', (e) => {
  if (sheetTouchStartY === null) return;
  const dy = e.changedTouches[0].clientY - sheetTouchStartY;
  sheetTouchStartY = null;
  friendsSheetEl.style.transform = '';
  if (dy > 75) closeFriendsModal();
});
document.getElementById('send-loc-req-btn').onclick = async () => {
  if (!state.user || state.user.isAnonymous) {
    showToast('Sign in with Google first to request a friend\'s live location.');
    return;
  }
  const raw = document.getElementById('friend-target-input').value.trim();
  if (!raw) return;
  const mutual = document.getElementById('friend-mutual-chk').checked;
  let targetUid = null;
  let targetName = raw;
  let targetEmail = '';
  try {
    if (!raw.includes('@') || raw.startsWith('@')) {
      const clean = raw.toLowerCase().replace(/^@/, '');
      const udoc = await getDoc(doc(db, 'usernames', clean));
      if (!udoc.exists()) {
        showToast(`User @${clean} not found.`);
        return;
      }
      targetUid = udoc.data().uid;
      targetName = `@${clean}`;
      targetEmail = udoc.data().email || '';
    } else {
      const q = query(collection(db, 'user_profiles'), where('email', '==', raw.toLowerCase()));
      const snap = await getDocs(q);
      if (snap.empty) {
        showToast(`No user found for ${raw}.`);
        return;
      }
      targetUid = snap.docs[0].id;
      const pdata = snap.docs[0].data();
      targetName = pdata.username ? `@${pdata.username}` : (pdata.displayName || raw);
      targetEmail = pdata.email || raw.toLowerCase();
    }
    if (targetUid === state.user.uid) {
      showToast('You cannot send a location request to yourself.');
      return;
    }
    const id = crypto.randomUUID();
    await setDoc(doc(db, 'live_location_sessions', id), {
      fromUid: state.user.uid,
      fromEmail: state.user.email || '',
      fromName: state.username ? `@${state.username}` : (state.user.displayName || 'Friend'),
      toUid: targetUid,
      toEmail: targetEmail,
      toName: targetName,
      fromSharing: mutual,
      toSharing: false,
      status: 'pending',
      updatedAtMs: Date.now(),
    });
    document.getElementById('friend-target-input').value = '';
    showToast(`Sent live location request to ${targetName}`);
  } catch (e) {
    showToast(`Request failed: ${e.message}`);
  }
};

document.getElementById('create-share-link-btn').onclick = async () => {
  if (!state.user || state.user.isAnonymous) {
    showToast('Sign in with Google first to create a live share link.');
    return;
  }
  const token = state.activeShareToken || crypto.randomUUID().slice(0, 12);
  state.activeShareToken = token;
  await broadcastLiveLocation();
  const url = `${window.location.origin}/?share=${token}`;
  try {
    await navigator.clipboard.writeText(url);
    showToast('Live location link copied!');
  } catch (_) {
    window.prompt('Copy your live location link:', url);
  }
};

async function refreshTileCacheCount() {
  const el = document.getElementById('set-cache-count');
  if (!el || !('caches' in window)) return;
  try {
    const cache = await caches.open('routemap-tiles-v1');
    const keys = await cache.keys();
    el.textContent = `${keys.length} tiles stored on this device`;
  } catch (_) {}
}

document.getElementById('clear-cache-btn').onclick = async () => {
  if ('caches' in window) {
    await caches.delete('routemap-tiles-v1');
  }
  await refreshTileCacheCount();
  showToast('Offline map cache cleared');
};

// ---------- Settings & Account Card ----------
function renderAccountCard() {
  const el = document.getElementById('settings-account-card');
  const u = state.user;
  if (u && !u.isAnonymous) {
    const name = u.displayName || u.email || 'Google User';
    el.innerHTML = `
      <div class="settings-row col" style="gap: 12px;">
        <div style="display:flex;align-items:center;gap:12px;width:100%;">
          <div class="avatar-circle">${escapeHtml(name[0].toUpperCase())}</div>
          <div style="min-width:0;flex:1;">
            <div class="row-title" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${escapeHtml(name)}</div>
            <div class="row-sub" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${escapeHtml(u.email || '')}</div>
          </div>
          <button id="settings-signout-btn" class="btn-text" style="color:#FF453A;padding:6px 8px;min-height:36px;font-size:14px;flex-shrink:0;">Sign out</button>
        </div>
        <div style="display:flex;gap:8px;width:100%;">
          <button id="settings-uname-btn" class="btn-chip flex-1">${state.username ? `@${escapeHtml(state.username)}` : 'Set @username'}</button>
          <button id="settings-sync-btn" class="btn-chip flex-1">Sync now</button>
        </div>
      </div>
    `;
    document.getElementById('settings-uname-btn').onclick = promptSetUsername;
    document.getElementById('settings-sync-btn').onclick = () => syncWithCloud({ uploadAllLocal: true });
    document.getElementById('settings-signout-btn').onclick = async () => {
      await signOut(auth);
      state.username = null;
      loadLocalRoutes();
      showToast('Signed out');
    };
  } else {
    el.innerHTML = `
      <div class="settings-row">
        <div>
          <div class="row-title">Sign in with Google</div>
          <div class="row-sub">Sync saved shortcuts across devices</div>
        </div>
        <button id="settings-signin-btn" class="btn-primary">Sign in</button>
      </div>
    `;
    document.getElementById('settings-signin-btn').onclick = async (e) => {
      const btn = e.currentTarget;
      btn.disabled = true;
      btn.innerHTML = '<span class="spinner"></span>';
      try {
        await startGoogleSignIn();
      } catch (err) {
        showToast(err.message || 'Sign-in failed');
        btn.disabled = false;
        btn.textContent = 'Sign in';
      }
    };
  }
}

// ---------- Tabs & Events ----------
function switchTab(name) {
  document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
  document.querySelectorAll('.tab-item').forEach((b) => b.classList.remove('active'));
  document.getElementById(`tab-${name}`).classList.add('active');
  document.querySelector(`.tab-item[data-tab="${name}"]`).classList.add('active');
  if (name === 'record') {
    setTimeout(() => map.invalidateSize(), 60);
  }
}

document.querySelectorAll('.tab-item').forEach((btn) => {
  btn.onclick = () => switchTab(btn.dataset.tab);
});

document.getElementById('recenter-btn').onclick = () => {
  state.followUser = true;
  document.getElementById('recenter-btn').classList.add('following');
  map.setView([state.userPos.lat, state.userPos.lng], 17, { animate: true });
};
const recordSheetEl = document.getElementById('record-sheet');
const sheetToggleBtn = document.getElementById('sheet-toggle-btn');
if (recordSheetEl && sheetToggleBtn) {
  sheetToggleBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    recordSheetEl.classList.toggle('collapsed');
  });

  recordSheetEl.addEventListener('click', (e) => {
    if (recordSheetEl.classList.contains('collapsed') && !e.target.closest('button')) {
      recordSheetEl.classList.remove('collapsed');
    }
  });

  let recTouchStartY = null;
  recordSheetEl.addEventListener('touchstart', (e) => {
    recTouchStartY = e.touches[0].clientY;
  }, { passive: true });
  recordSheetEl.addEventListener('touchmove', (e) => {
    if (recTouchStartY === null) return;
    const dy = e.touches[0].clientY - recTouchStartY;
    if (dy > 0 && !recordSheetEl.classList.contains('collapsed')) {
      recordSheetEl.style.transform = `translateY(${Math.min(dy * 0.45, 36)}px)`;
    } else if (dy < 0 && recordSheetEl.classList.contains('collapsed')) {
      recordSheetEl.style.transform = `translateY(${Math.max(dy * 0.45, -24)}px)`;
    }
  }, { passive: true });
  recordSheetEl.addEventListener('touchend', (e) => {
    if (recTouchStartY === null) return;
    const dy = e.changedTouches[0].clientY - recTouchStartY;
    recTouchStartY = null;
    recordSheetEl.style.transform = '';
    if (dy > 32) {
      recordSheetEl.classList.add('collapsed');
    } else if (dy < -28) {
      recordSheetEl.classList.remove('collapsed');
    }
  });
}

document.getElementById('start-rec-btn').onclick = () => startRecording({ simulate: false });
document.getElementById('mini-rec-btn')?.addEventListener('click', (e) => {
  e.stopPropagation();
  startRecording({ simulate: false });
});
document.getElementById('sim-rec-btn').onclick = () => startRecording({ simulate: true });
document.getElementById('add-pin-btn').onclick = dropPin;
document.getElementById('stop-save-btn').onclick = stopAndSaveRecording;
document.getElementById('cancel-rec-btn').onclick = cancelRecording;
document.getElementById('nav-stop-btn').onclick = stopNavigation;
document.getElementById('sync-routes-btn').onclick = () => syncWithCloud({ uploadAllLocal: true });

document.getElementById('routes-filter-input').addEventListener('input', (e) => {
  state.filterQuery = e.target.value;
  renderRoutes();
});
document.querySelectorAll('.seg-btn').forEach((btn) => {
  btn.onclick = () => {
    document.querySelectorAll('.seg-btn').forEach((b) => b.classList.remove('active'));
    btn.classList.add('active');
    state.filterMode = btn.dataset.filter;
    renderRoutes();
  };
});

document.getElementById('gpx-import-input').addEventListener('change', async (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  const text = await file.text();
  const docXml = new DOMParser().parseFromString(text, 'application/xml');
  const pts = Array.from(docXml.querySelectorAll('trkpt')).map((el) => ({
    lat: parseFloat(el.getAttribute('lat')),
    lng: parseFloat(el.getAttribute('lon')),
  }));
  if (pts.length < 2) {
    showToast('Invalid GPX file');
    return;
  }
  const route = {
    id: crypto.randomUUID(),
    name: file.name.replace(/\.gpx$/i, ''),
    points: pts,
    waypoints: [],
    distanceMeters: totalDistance(pts),
    durationSeconds: 0,
    createdAt: new Date().toISOString(),
    isCloudBackedUp: state.settings.defaultCloudSync,
    ownerId: ownerId(),
  };
  state.routes.unshift(route);
  saveLocalRoutes();
  renderRoutes();
  showToast(`Imported "${route.name}"`);
});

// Settings bindings
const voiceChk = document.getElementById('set-voice');
const autoCacheChk = document.getElementById('set-autocache');
const offRouteSlider = document.getElementById('set-offroute');
const offRouteVal = document.getElementById('set-offroute-val');
const cloudChk = document.getElementById('set-cloud');

voiceChk.checked = state.settings.voiceGuidanceEnabled;
autoCacheChk.checked = state.settings.autoCacheRouteTiles;
offRouteSlider.value = state.settings.offRouteThresholdMeters;
offRouteVal.textContent = `${state.settings.offRouteThresholdMeters} m`;
cloudChk.checked = state.settings.defaultCloudSync;

voiceChk.onchange = () => { state.settings.voiceGuidanceEnabled = voiceChk.checked; saveSettings(); };
autoCacheChk.onchange = () => { state.settings.autoCacheRouteTiles = autoCacheChk.checked; saveSettings(); };
offRouteSlider.oninput = () => {
  state.settings.offRouteThresholdMeters = Number(offRouteSlider.value);
  offRouteVal.textContent = `${state.settings.offRouteThresholdMeters} m`;
  saveSettings();
};
cloudChk.onchange = () => { state.settings.defaultCloudSync = cloudChk.checked; saveSettings(); };

// Onboarding & Login navigation
document.getElementById('open-welcome-btn').onclick = () => {
  document.getElementById('onboarding-view').classList.remove('hidden');
};
document.getElementById('onboarding-continue').onclick = () => {
  localStorage.setItem('rm_onboarding_done_v1', '1');
  document.getElementById('onboarding-view').classList.add('hidden');
  document.getElementById('login-view').classList.remove('hidden');
};
document.getElementById('onboarding-skip').onclick = () => {
  localStorage.setItem('rm_onboarding_done_v1', '1');
  document.getElementById('onboarding-view').classList.add('hidden');
  document.getElementById('login-view').classList.remove('hidden');
};
document.getElementById('login-guest-btn').onclick = () => {
  document.getElementById('login-view').classList.add('hidden');
};
document.getElementById('login-google-btn').onclick = async () => {
  const btn = document.getElementById('login-google-btn');
  const errEl = document.getElementById('login-error');
  errEl.classList.add('hidden');
  btn.disabled = true;
  document.getElementById('login-google-label').textContent = 'Signing in...';
  try {
    await startGoogleSignIn();
    document.getElementById('login-view').classList.add('hidden');
  } catch (err) {
    errEl.textContent = err.message || 'Google Sign-In failed.';
    errEl.classList.remove('hidden');
    btn.disabled = false;
    document.getElementById('login-google-label').textContent = 'Continue with Google';
  }
};

// ---------- Boot ----------
onAuthStateChanged(auth, (user) => {
  state.user = user;
  renderAccountCard();
  loadLocalRoutes();
  subscribeLiveSessions();
  if (user && !user.isAnonymous) {
    loadMyUsername();
    subscribeCloudRoutes();
    syncWithCloud();
  } else if (state.routesUnsub) {
    state.routesUnsub();
    state.routesUnsub = null;
  }
});

(async function boot() {
  await authPersistenceReady;
  startGpsWatch();
  startCompassWatch();
  watchSharedLinkIfPresent();
  refreshTileCacheCount();
  renderAccountCard();
  loadLocalRoutes();
  importSharedRouteFromUrl();
  await completePendingGoogleRedirect();

  if (!localStorage.getItem('rm_onboarding_done_v1') && !auth.currentUser) {
    document.getElementById('onboarding-view').classList.remove('hidden');
  }
})();
