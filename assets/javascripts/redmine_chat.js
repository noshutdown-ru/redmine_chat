/* Redmine Chat - client side */
(function () {
  "use strict";
  var cfg = window.RedmineChatConfig;
  if (!cfg) { return; }

  var origTitle = document.title;

  function csrf() {
    var m = document.querySelector('meta[name="csrf-token"]');
    return m ? m.getAttribute('content') : '';
  }

  // ---------- Sound (Web Audio API, native, no asset needed) ----------
  var audioCtx = null;
  function beep() {
    if (!cfg.soundEnabled) { return; }
    try {
      var Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx) { return; }
      audioCtx = audioCtx || new Ctx();
      var osc = audioCtx.createOscillator();
      var gain = audioCtx.createGain();
      osc.type = 'sine';
      osc.frequency.value = 660;
      gain.gain.value = 0.06;
      osc.connect(gain);
      gain.connect(audioCtx.destination);
      osc.start();
      gain.gain.exponentialRampToValueAtTime(0.0001, audioCtx.currentTime + 0.3);
      osc.stop(audioCtx.currentTime + 0.32);
    } catch (e) { /* ignore */ }
  }

  // ---------- Desktop notifications (native Notification API) ----------
  function requestDesktop() {
    if (!cfg.desktopEnabled) { return; }
    if (!('Notification' in window)) { return; }
    if (Notification.permission === 'default') {
      try { Notification.requestPermission(); } catch (e) { /* ignore */ }
    }
  }
  function desktopNotify(title, body, url) {
    if (!cfg.desktopEnabled) { return; }
    if (!('Notification' in window)) { return; }
    if (Notification.permission !== 'granted') { return; }
    try {
      var n = new Notification(title, { body: body || '' });
      if (url) {
        n.onclick = function () { window.focus(); window.location.href = url; };
      }
    } catch (e) { /* ignore */ }
  }

  // ---------- Top-menu unread badge ----------
  function topLink() {
    var link = document.querySelector('#top-menu a.redmine-chat-menu');
    if (link) { return link; }
    var links = document.querySelectorAll('#top-menu a');
    for (var i = 0; i < links.length; i++) {
      var href = (links[i].getAttribute('href') || '').replace(/\/+$/, '');
      if (href === cfg.chatUrl || href.slice(-5) === '/chat') { return links[i]; }
    }
    return null;
  }
  function setBadge(count) {
    var link = topLink();
    if (!link) { return; }
    var badge = link.querySelector('.rc-badge');
    if (count > 0) {
      if (!badge) {
        badge = document.createElement('span');
        badge.className = 'rc-badge';
        link.appendChild(badge);
      }
      badge.textContent = count > 99 ? '99+' : String(count);
      badge.style.display = '';
    } else if (badge) {
      badge.style.display = 'none';
    }
  }
  function setTitleBadge(count) {
    document.title = count > 0 ? '(' + (count > 99 ? '99+' : count) + ') ' + origTitle : origTitle;
  }

  // ---------- Notifications handling ----------
  var lastNotifId = parseInt(localStorage.getItem('rc_last_notif') || '0', 10) || 0;
  function handleNotifications(list) {
    if (!list || !list.length) { return; }
    var maxId = lastNotifId;
    var fresh = [];
    list.forEach(function (n) {
      if (n.id > lastNotifId) { fresh.push(n); }
      if (n.id > maxId) { maxId = n.id; }
    });
    if (fresh.length) {
      beep();
      var first = fresh[0];
      var title = first.subject ? ('Issue: ' + first.subject) : (first.message || 'Redmine');
      desktopNotify(title, first.message, first.url);
    }
    if (maxId > lastNotifId) {
      lastNotifId = maxId;
      localStorage.setItem('rc_last_notif', String(maxId));
    }
  }

  // ---------- Chat page ----------
  var app = document.getElementById('redmine-chat-app');
  var activeRoom = app ? (parseInt(app.getAttribute('data-room-id') || '0', 10) || 0) : 0;
  var lastMsgId = app ? (parseInt(app.getAttribute('data-last-id') || '0', 10) || 0) : 0;

  function escapeHtml(s) {
    var d = document.createElement('div');
    d.textContent = (s == null) ? '' : s;
    return d.innerHTML;
  }

  function appendMessage(m) {
    var box = document.getElementById('rc-messages');
    if (!box) { return; }
    if (box.querySelector('[data-id="' + m.id + '"]')) { return; }
    var div = document.createElement('div');
    div.className = 'rc-message' + (m.mine ? ' mine' : '');
    div.setAttribute('data-id', m.id);
    var content = escapeHtml(m.content).split('\n').join('<br>');
    div.innerHTML =
      '<div class="rc-meta"><span class="rc-author">' + escapeHtml(m.author) +
      '</span> <span class="rc-time">' + escapeHtml(m.created_at) + '</span></div>' +
      '<div class="rc-content">' + content + '</div>';
    box.appendChild(div);
    box.scrollTop = box.scrollHeight;
  }

  function updateRoomBadges(perRoom) {
    if (!perRoom) { return; }
    var badges = document.querySelectorAll('.rc-room-badge');
    for (var i = 0; i < badges.length; i++) {
      var rid = parseInt(badges[i].getAttribute('data-room-id'), 10);
      var c = perRoom[rid];
      if (c && rid !== activeRoom) {
        badges[i].textContent = c;
        badges[i].style.display = '';
      } else {
        badges[i].style.display = 'none';
      }
    }
  }

  function pollOnce() {
    var url = cfg.pollUrl;
    var params = [];
    if (activeRoom) {
      params.push('room_id=' + activeRoom);
      params.push('since_id=' + lastMsgId);
    }
    if (params.length) { url += '?' + params.join('&'); }

    fetch(url, { headers: { 'Accept': 'application/json' }, credentials: 'same-origin' })
      .then(function (r) { return r.json(); })
      .then(function (data) {
        var total = (data.unread_messages || 0) + (data.unread_notifications || 0);
        setBadge(total);
        setTitleBadge(total);
        handleNotifications(data.notifications);
        updateRoomBadges(data.unread_per_room);

        if (data.messages && data.messages.length) {
          var hadOther = false;
          data.messages.forEach(function (m) {
            if (m.id > lastMsgId) { lastMsgId = m.id; }
            if (!m.mine) { hadOther = true; }
            appendMessage(m);
          });
          if (app) { app.setAttribute('data-last-id', String(lastMsgId)); }
          if (hadOther) { beep(); }
        }
      })
      .catch(function () { /* ignore transient errors */ });
  }

  function sendMessage(roomId, content) {
    var fd = new FormData();
    fd.append('content', content);
    fd.append('authenticity_token', csrf());
    return fetch(cfg.chatUrl + '/room/' + roomId + '/messages', {
      method: 'POST',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf() },
      credentials: 'same-origin',
      body: fd
    }).then(function (r) { return r.json(); });
  }

  function initChatPage() {
    if (!app) { return; }
    var form = document.getElementById('rc-send-form');
    var input = document.getElementById('rc-input');
    var box = document.getElementById('rc-messages');
    if (box) { box.scrollTop = box.scrollHeight; }
    if (!form) { return; }

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var content = (input.value || '').trim();
      if (!content) { return; }
      var roomId = form.getAttribute('data-room-id');
      input.value = '';
      sendMessage(roomId, content).then(function (m) {
        if (m && m.id) {
          if (m.id > lastMsgId) { lastMsgId = m.id; }
          appendMessage(m);
        }
      });
    });

    input.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' && !e.shiftKey) {
        e.preventDefault();
        if (form.requestSubmit) { form.requestSubmit(); }
        else { form.dispatchEvent(new Event('submit', { cancelable: true })); }
      }
    });
  }

  function start() {
    requestDesktop();
    initChatPage();
    pollOnce();
    var interval = Math.max(3000, cfg.pollInterval || 8000);
    setInterval(pollOnce, interval);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }
})();
