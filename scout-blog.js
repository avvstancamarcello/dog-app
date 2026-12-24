'use strict';

const SUPABASE_URL = 'https://qnccomvgnahgzblrrxoa.supabase.co';
const SUPABASE_ANON_KEY = 'sb_publishable_zgNI-jRuomtu3endnrZfag_ZDg8k7iF';
const MAX_PHOTO_BYTES = 5 * 1024 * 1024;
const allowedPhotos = ['image/jpeg', 'image/png', 'image/webp'];
const $ = id => document.getElementById(id);
let client;
let currentUser = null;
let uploadedPhoto = null;

function message(id, text, isError = false) {
  const el = $(id);
  el.textContent = text;
  el.className = 'status-banner is-visible ' + (isError ? 'is-error' : 'is-success');
}

function safeWebUrl(value) {
  try {
    const url = new URL(value);
    return ['https:', 'http:'].includes(url.protocol) ? url.href : null;
  } catch {
    return null;
  }
}

function youtubeThumbnail(value) {
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase().replace(/^www\./, '');
    let id;
    if (host === 'youtu.be') id = url.pathname.split('/')[1];
    else if (host === 'youtube.com' || host === 'm.youtube.com') {
      id = url.pathname === '/watch' ? url.searchParams.get('v') :
        /^\/(?:shorts|embed|live)\//.test(url.pathname) ? url.pathname.split('/')[2] : null;
    }
    return id && /^[\w-]{11}$/.test(id) ? `https://i.ytimg.com/vi/${id}/hqdefault.jpg` : null;
  } catch {
    return null;
  }
}

function updateSession(user) {
  const previousId = currentUser?.id;
  currentUser = user && !user.is_anonymous ? user : null;
  $('auth-form').hidden = !!currentUser;
  $('signed-in').hidden = !currentUser;
  $('publish-form').hidden = !currentUser;
  if (previousId !== currentUser?.id) {
    $('publish-form').reset();
    uploadedPhoto = null;
  }
  if (currentUser) {
    $('account-label').textContent = `Accesso effettuato: ${currentUser.email || 'gruppo scout'}`;
    if (previousId !== currentUser.id) $('field-group').value = currentUser.user_metadata?.gruppo_scout || '';
  }
}

async function loadVideos() {
  const container = $('feed-container');
  container.textContent = 'Caricamento dei video approvati…';
  const videos = [];
  const pageSize = 100;
  for (let offset = 0; ; offset += pageSize) {
    const { data, error } = await client.from('scout_videos')
      .select('id,gruppo_scout,citta,titolo,video_url,thumbnail_url,created_at')
      .eq('approvato', true).order('created_at', { ascending: false })
      .order('id', { ascending: false }).range(offset, offset + pageSize - 1);
    if (error) {
      container.textContent = '';
      message('board-feedback', `Impossibile caricare la bacheca: ${error.message}`, true);
      return;
    }
    videos.push(...data);
    if (data.length < pageSize) break;
  }
  $('board-feedback').className = 'status-banner';
  container.textContent = '';
  if (!videos.length) {
    container.textContent = 'Non ci sono ancora video approvati.';
    return;
  }
  for (const video of videos) {
    const card = document.createElement('article');
    card.className = 'post-card';
    const videoUrl = safeWebUrl(video.video_url);
    const thumbnail = safeWebUrl(video.thumbnail_url) || (videoUrl && youtubeThumbnail(videoUrl));
    if (thumbnail) {
      const media = document.createElement('div');
      media.className = 'post-media';
      const image = document.createElement('img');
      image.src = thumbnail;
      image.alt = `Anteprima del video di ${video.gruppo_scout}`;
      image.loading = 'lazy';
      media.appendChild(image);
      card.appendChild(media);
    }
    const body = document.createElement('div');
    body.className = 'post-body';
    const title = document.createElement('h3');
    title.textContent = video.titolo;
    const byline = document.createElement('p');
    byline.className = 'post-byline';
    byline.textContent = [video.gruppo_scout, video.citta].filter(Boolean).join(' • ');
    body.append(title, byline);
    if (videoUrl) {
      const link = document.createElement('a');
      link.className = 'btn btn-secondary';
      link.href = videoUrl;
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
      link.textContent = 'Guarda il video →';
      body.appendChild(link);
    } else {
      const notice = document.createElement('p');
      notice.textContent = 'Il collegamento video non è valido.';
      body.appendChild(notice);
    }
    card.appendChild(body);
    container.appendChild(card);
  }
}

async function authenticate(event) {
  event.preventDefault();
  const action = event.submitter?.value;
  const email = $('auth-email').value.trim();
  const password = $('auth-password').value;
  const group = $('auth-group').value.trim();
  if (action === 'signup' && !group) {
    message('auth-feedback', 'Inserisci il nome del gruppo per registrarti.', true);
    return;
  }
  const buttons = $('auth-form').querySelectorAll('button');
  buttons.forEach(button => { button.disabled = true; });
  try {
    const result = action === 'signup'
      ? await client.auth.signUp({
        email, password,
        options: {
          data: { gruppo_scout: group },
          emailRedirectTo: new URL('blog.html', window.location.href).href
        }
      })
      : await client.auth.signInWithPassword({ email, password });
    if (result.error) throw result.error;
    $('auth-password').value = '';
    if (action === 'signup' && !result.data.session) {
      message('auth-feedback', 'Se richiesto, conferma l’indirizzo email dal messaggio ricevuto, poi accedi. Se l’account esiste già, prova ad accedere.');
    } else {
      updateSession(result.data.user);
      message('auth-feedback', 'Accesso effettuato.');
    }
  } catch (error) {
    message('auth-feedback', `Operazione non riuscita: ${error.message}`, true);
  } finally {
    buttons.forEach(button => { button.disabled = false; });
  }
}

async function publish(event) {
  event.preventDefault();
  if (!currentUser) {
    message('publish-feedback', 'Accedi con un account scout registrato.', true);
    return;
  }
  const group = $('field-group').value.trim();
  const city = $('field-city').value.trim();
  const title = $('field-title').value.trim();
  const videoUrl = safeWebUrl($('field-video-url').value.trim());
  const file = $('field-photo-file').files[0];
  if (!group || !title || !videoUrl) {
    message('publish-feedback', 'Inserisci gruppo, titolo e un link video http o https valido.', true);
    return;
  }
  if (file && (!allowedPhotos.includes(file.type) || file.size > MAX_PHOTO_BYTES)) {
    message('publish-feedback', 'Scegli una foto JPEG, PNG o WebP di massimo 5 MB.', true);
    return;
  }
  const button = $('btn-publish');
  const userId = currentUser.id;
  button.disabled = true;
  try {
    let thumbnailUrl = null;
    if (file) {
      if (!uploadedPhoto || uploadedPhoto.file !== file || uploadedPhoto.userId !== userId) {
        const path = `${userId}/${crypto.randomUUID()}`;
        const { error } = await client.storage.from('scout-thumbnails').upload(path, file, { contentType: file.type });
        if (error) throw error;
        const { data } = client.storage.from('scout-thumbnails').getPublicUrl(path);
        uploadedPhoto = { file, userId, url: data.publicUrl };
      }
      thumbnailUrl = uploadedPhoto.url;
    }
    if (currentUser?.id !== userId) throw new Error('La sessione è cambiata durante l’invio');
    const { error } = await client.from('scout_videos').insert({
      user_id: userId, gruppo_scout: group, citta: city || null,
      titolo: title, video_url: videoUrl, thumbnail_url: thumbnailUrl
    });
    if (error) throw error;
    $('publish-form').reset();
    if (currentUser?.id === userId) $('field-group').value = currentUser.user_metadata?.gruppo_scout || group;
    uploadedPhoto = null;
    message('publish-feedback', 'Video inviato: sarà visibile nella bacheca dopo l’approvazione.');
  } catch (error) {
    message('publish-feedback', `Invio non riuscito: ${error.message}. I dati del modulo sono conservati: puoi riprovare.`, true);
  } finally {
    button.disabled = false;
  }
}

let timer = null;
let beat = 0;
let audio;
const cues = ['Battito mano destra su palmo compagno', 'Batti cinque alto a due mani',
  'Braccia incrociate sul cuore', 'Passo di marcia in avanti con battito di piedi'];
function selectBeat(value) {
  beat = value;
  document.querySelectorAll('.season-cell').forEach(cell => {
    cell.classList.toggle('is-active-beat', Number(cell.dataset.beat) === value);
  });
  $('rhythm-cue-text').textContent = `[${value}] ${cues[value - 1]}`;
}
window.selectBeat = selectBeat;
window.toggleMetronome = function () {
  if (timer) {
    clearInterval(timer);
    timer = null;
    $('metronome-label').textContent = 'Avvia ritmo 104 BPM';
    return;
  }
  function tick() {
    selectBeat(beat % 4 + 1);
    const AudioCtor = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtor) return;
    audio ||= new AudioCtor();
    if (audio.state === 'suspended') audio.resume().catch(error => console.error('Audio non disponibile:', error));
    const oscillator = audio.createOscillator();
    const gain = audio.createGain();
    oscillator.type = 'triangle';
    oscillator.frequency.value = beat % 2 ? 660 : 440;
    gain.gain.setValueAtTime(0.14, audio.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.001, audio.currentTime + 0.08);
    oscillator.connect(gain);
    gain.connect(audio.destination);
    oscillator.start();
    oscillator.stop(audio.currentTime + 0.09);
  }
  beat = 0;
  tick();
  timer = setInterval(tick, 60000 / 104);
  $('metronome-label').textContent = 'Ferma ritmo';
};

async function init() {
  selectBeat(1);
  if (!window.supabase) {
    message('auth-feedback', 'Connessione a Supabase non disponibile. Ricarica la pagina quando sei online.', true);
    message('board-feedback', 'Impossibile caricare la bacheca senza connessione.', true);
    return;
  }
  client = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    auth: { storageKey: 'dogapp-scout-auth' }
  });
  $('auth-form').addEventListener('submit', authenticate);
  $('publish-form').addEventListener('submit', publish);
  $('sign-out').addEventListener('click', async () => {
    const { error } = await client.auth.signOut();
    if (error) message('auth-feedback', `Disconnessione non riuscita: ${error.message}`, true);
    else {
      updateSession(null);
      message('auth-feedback', 'Disconnessione effettuata.');
    }
  });
  client.auth.onAuthStateChange((_event, session) => updateSession(session?.user));
  const { data, error } = await client.auth.getSession();
  if (error) message('auth-feedback', `Impossibile verificare l’accesso: ${error.message}`, true);
  else updateSession(data.session?.user);
  try {
    await loadVideos();
  } catch (error) {
    $('feed-container').textContent = '';
    message('board-feedback', `Impossibile caricare la bacheca: ${error.message}`, true);
  }
}

init();
