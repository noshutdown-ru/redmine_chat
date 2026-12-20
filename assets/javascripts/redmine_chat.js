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
    if (Notification.permission !== 'default') { return; }
    // Browsers only allow permission prompts from a user gesture, so ask on
    // the first click instead of on page load.
    var askOnce = function () {
      document.removeEventListener('click', askOnce);
      if (Notification.permission === 'default') {
        try { Notification.requestPermission(); } catch (e) { /* ignore */ }
      }
    };
    document.addEventListener('click', askOnce);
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
    if (link) {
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
    var launcherBadge = document.querySelector('#rc-launcher-badge');
    if (launcherBadge) {
      if (count > 0) {
        launcherBadge.textContent = count > 99 ? '99+' : String(count);
        launcherBadge.style.display = '';
      } else {
        launcherBadge.style.display = 'none';
      }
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

  function appendMessage(m, boxId) {
    var box = document.getElementById(boxId || 'rc-messages');
    if (!box) { return; }
    if (box.querySelector('[data-id="' + m.id + '"]')) { return; }
    var nearBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 60;
    var div = document.createElement('div');
    div.className = 'rc-message' + (m.mine ? ' mine' : '');
    div.setAttribute('data-id', m.id);
    var content = escapeHtml(m.content).split('\n').join('<br>');
    div.innerHTML =
      '<div class="rc-meta"><span class="rc-author">' + escapeHtml(m.author) +
      '</span> <span class="rc-time">' + escapeHtml(m.created_at) + '</span></div>' +
      '<div class="rc-content">' + content + '</div>';
    box.appendChild(div);
    if (nearBottom || m.mine) { box.scrollTop = box.scrollHeight; }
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
        if (data.rooms) { lastRooms = data.rooms; }
        if (data.unread_per_room) { lastPerRoom = data.unread_per_room; }
        if (data.issues) { lastIssues = data.issues; }
        if (data.online) {
          onlineSet = {};
          data.online.forEach(function (id) { onlineSet[id] = true; });
        }
        if (data.pref && data.pref !== lastPref) {
          lastPref = data.pref;
          var sel = widgetEl('rc-pref-select');
          if (sel && sel.value !== lastPref) { sel.value = lastPref; }
        }
        if (data.mutes) {
          mutedSet = {};
          data.mutes.forEach(function (mm) { mutedSet[mm.t + ':' + mm.id] = true; });
        }
        updateMuteBtn();
        if (widgetOpen) { renderSideLists(); }
        if (widgetOpen && chatMode === 'room') {
          var rr = lastRooms.filter(function (x) { return x.id === activeId; })[0];
          if (rr) { setWidgetTitle(rr.name, rr.other_user_id); }
        }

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

  // ---------- Floating chat sidebar ----------
  var widgetRoot = document.getElementById('rc-widget-root');
  var widget = document.getElementById('rc-widget');
  var chatLabel = widgetRoot ? (widgetRoot.getAttribute('data-chat-label') || 'Chat') : 'Chat';
  var emptyLabel = widgetRoot ? (widgetRoot.getAttribute('data-empty-label') || '') : '';
  var issueLabel = widgetRoot ? (widgetRoot.getAttribute('data-issue-label') || 'Issue') : 'Issue';
  var selectLabel = widgetRoot ? (widgetRoot.getAttribute('data-select-chat') || '') : '';
  var pageMode = widgetRoot ? widgetRoot.getAttribute('data-page-mode') === '1' : false;

  var widgetOpen = false;
  var chatMode = 'none'; // 'none' | 'issue' | 'room'
  var activeId = 0;
  var activeLastId = 0;
  var activeDate = ''; // date of the last rendered message, for day separators
  var lastRooms = [];
  var lastPerRoom = {};
  var lastIssues = [];
  var onlineSet = {};
  var mentionTimer = null;
  var viewMode = 'main'; // 'main' | 'thread'
  var threadRootId = 0;
  var threadLastId = 0;
  var threadDate = '';
  var threadRootRendered = false;
  var threadLabel = widgetRoot ? (widgetRoot.getAttribute('data-thread-label') || 'Thread') : 'Thread';
  var customEmojiUrls = {};
  var reactionTargetId = 0;
  var lastPref = 'all';
  var mutedSet = {};
  var leaveConfirmText = widgetRoot ? (widgetRoot.getAttribute('data-leave-confirm') || 'Leave this channel?') : '';

  function issueBase() {
    return cfg.pollUrl.replace(/\/chat\/poll$/, '');
  }

  function issueIdOnPage() {
    var m = window.location.pathname.match(/\/issues\/(\d+)/);
    return m ? parseInt(m[1], 10) : 0;
  }

  function widgetEl(id) { return document.getElementById(id); }

  function escapeAttr(s) {
    return String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');
  }

  function avatarHtml(url, name, cls) {
    if (url) {
      return '<img class="' + cls + '" src="' + escapeAttr(url) + '" alt="">';
    }
    var initials = (name || '?').trim().split(/\s+/).map(function (p) { return p[0] || ''; }).join('').slice(0, 2).toUpperCase();
    return '<span class="' + cls + ' rc-avatar-fallback">' + escapeHtml(initials) + '</span>';
  }

  function linkify(escaped) {
    return escaped
      .replace(/(https?:\/\/[^\s<]+)/g, '<a href="$1" target="_blank" rel="noopener">$1</a>')
      .replace(/(^|[\s(])#(\d+)\b/g, '$1<a href="' + cfg.chatUrl.replace(/\/chat$/, '') + '/issues/$2">#$2</a>')
      .replace(/@g:([a-zA-Z0-9_-]+)/g, '<span class="rc-mention">@g:$1</span>')
      .replace(/@r:([a-zA-Z0-9_-]+)/g, '<span class="rc-mention">@r:$1</span>')
      .replace(/@([a-zA-Z0-9_.-]+)/g, '<span class="rc-mention">@$1</span>')
      .replace(/:([a-zA-Z0-9_+-]+):/g, function (whole, name) {
        var url = customEmojiUrls[name];
        if (!url) { return whole; }
        return '<img class="rc-cemoji" src="' + escapeAttr(url) + '" alt=":' + escapeAttr(name) + ':" title=":' + escapeAttr(name) + ':">';
      });
  }

  function updateReplyChip(m) {
    var box = widgetEl('rc-widget-messages');
    if (!box) { return; }
    var chip = box.querySelector('.rc-replies[data-parent="' + m.parent_id + '"]');
    if (!chip) { return; }
    var count = parseInt(chip.getAttribute('data-count') || '0', 10) + 1;
    chip.setAttribute('data-count', String(count));
    chip.textContent = '↩ ' + count;
    if (!m.mine) { chip.classList.add('new'); }
  }

  function appendMessage(m, boxId) {
    var box = widgetEl(boxId);
    if (!box) { return; }
    if (box.querySelector('[data-id="' + m.id + '"]')) { return; }
    if (m.parent_id) { updateReplyChip(m); return; }

    var day = (m.created_at || '').slice(0, 10);
    if (day && day !== activeDate) {
      activeDate = day;
      var sep = document.createElement('div');
      sep.className = 'rc-day-sep';
      sep.textContent = day;
      box.appendChild(sep);
    }

    var nearBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 80;
    var div = document.createElement('div');
    div.className = 'rc-message rc-m' + (m.mine ? ' mine' : '');
    div.setAttribute('data-id', m.id);
    var content = linkify(escapeHtml(m.content).split('\n').join('<br>'));
    var actions =
      '<div class="rc-react-row" data-row="' + m.id + '">' +
      '<button type="button" class="rc-replies" data-parent="' + m.id + '" data-count="' + (m.replies || 0) + '">↩' +
      (m.replies ? ' ' + m.replies : '') + '</button>' +
      '<button type="button" class="rc-react-add" data-target="' + m.id + '">＋</button></div>';
    var inner =
      '<div class="rc-m-body">' +
      '<div class="rc-meta"><span class="rc-author">' + escapeHtml(m.author) +
      '</span> <span class="rc-time">' + escapeHtml(m.created_at) + '</span></div>' +
      '<div class="rc-content">' + content + '</div>' + actions + '</div>';
    if (m.mine) {
      div.innerHTML = inner;
    } else {
      div.innerHTML = avatarHtml(m.avatar, m.author, 'rc-m-avatar') + inner;
    }
    box.appendChild(div);
    if (nearBottom || m.mine) { box.scrollTop = box.scrollHeight; }
  }

  // ----- conversation list (left column) -----
  function renderItem(opts) {
    var item = document.createElement('a');
    item.className = 'rc-item' + (opts.active ? ' active' : '');
    item.setAttribute('href', opts.href || '#');
    var html = '';
    if (opts.avatarHtml) { html += opts.avatarHtml; }
    var name = document.createElement('span');
    name.className = 'rc-item-name';
    name.textContent = opts.name;
    var badge = document.createElement('span');
    badge.className = 'rc-item-badge';
    if (opts.unread) {
      badge.textContent = opts.unread > 99 ? '99+' : String(opts.unread);
    } else {
      badge.style.display = 'none';
    }
    if (opts.online !== undefined) {
      var dot = document.createElement('span');
      dot.className = 'rc-online-dot' + (opts.online ? ' on' : '');
      item.appendChild(dot);
    }
    item.appendChild(name);
    item.appendChild(badge);
    if (html) { item.insertAdjacentHTML('afterbegin', html); }
    item.addEventListener('click', function (e) {
      e.preventDefault();
      opts.onClick();
    });
    return item;
  }

  function renderSideLists() {
    if (!widgetRoot) { return; }

    var secIssues = widgetEl('rc-sec-issues').querySelector('.rc-items');
    var secDirect = widgetEl('rc-sec-direct').querySelector('.rc-items');
    var secGroups = widgetEl('rc-sec-groups').querySelector('.rc-items');
    secIssues.innerHTML = '';
    secDirect.innerHTML = '';
    secGroups.innerHTML = '';

    lastIssues.forEach(function (iss) {
      var label = '#' + iss.id + ' ' + (iss.subject || '');
      secIssues.appendChild(renderItem({
        name: label,
        unread: iss.unread,
        active: chatMode === 'issue' && activeId === iss.id,
        href: cfg.chatUrl.replace(/\/chat$/, '') + '/issues/' + iss.id,
        onClick: function () { openIssue(iss.id); }
      }));
    });
    widgetEl('rc-sec-issues').style.display = lastIssues.length ? '' : 'none';

    var directCount = 0, groupCount = 0;
    lastRooms.forEach(function (r) {
      if (r.is_direct) {
        directCount++;
        secDirect.appendChild(renderItem({
          name: r.name,
          unread: lastPerRoom[r.id],
          avatarHtml: avatarHtml(r.avatar, r.name, 'rc-avatar'),
          online: r.other_user_id ? !!onlineSet[r.other_user_id] : undefined,
          active: chatMode === 'room' && activeId === r.id,
          onClick: function () { openRoom(r.id, r.name); }
        }));
      } else {
        groupCount++;
        secGroups.appendChild(renderItem({
          name: r.name,
          unread: lastPerRoom[r.id],
          avatarHtml: '<span class="rc-avatar rc-avatar-fallback rc-avatar-group">#</span>',
          active: chatMode === 'room' && activeId === r.id,
          onClick: function () { openRoom(r.id, r.name); }
        }));
      }
    });
    widgetEl('rc-sec-direct').style.display = directCount ? '' : 'none';
    widgetEl('rc-sec-groups').style.display = groupCount ? '' : 'none';
  }

  // ----- people search (new direct message) -----
  function renderSearchResults(users) {
    var box = widgetEl('rc-side-results');
    if (!box) { return; }
    box.innerHTML = '';
    if (!users.length) {
      var e = document.createElement('div');
      e.className = 'rc-widget-empty';
      e.textContent = emptyLabel;
      box.appendChild(e);
    }
    users.forEach(function (u) {
      box.appendChild(renderItem({
        name: u.name,
        avatarHtml: avatarHtml(u.avatar, u.name, 'rc-avatar'),
        online: !!u.online,
        onClick: function () {
          box.style.display = 'none';
          widgetEl('rc-side-search').value = '';
          startDirect(u.id, u.name);
        }
      }));
    });
    box.style.display = '';
  }

  function searchPeople(q) {
    fetch(cfg.chatUrl + '/users?q=' + encodeURIComponent(q), {
      headers: { 'Accept': 'application/json' }, credentials: 'same-origin'
    }).then(function (r) { return r.json(); })
      .then(renderSearchResults)
      .catch(function () { /* ignore */ });
  }

  function initSearch() {
    var input = widgetEl('rc-side-search');
    var results = widgetEl('rc-side-results');
    if (!input || !results) { return; }
    var timer = null;
    input.addEventListener('input', function () {
      var q = (input.value || '').trim();
      clearTimeout(timer);
      if (!q) { results.style.display = 'none'; results.innerHTML = ''; return; }
      timer = setTimeout(function () { searchPeople(q); }, 250);
    });
    input.addEventListener('focus', function () {
      if ((input.value || '').trim()) { searchPeople(input.value.trim()); }
    });
  }

  function startDirect(userId, name) {
    fetch(cfg.chatUrl + '/rooms', {
      method: 'POST',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      credentials: 'same-origin',
      body: 'authenticity_token=' + encodeURIComponent(csrf()) + '&target_user_id=' + encodeURIComponent(userId)
    }).then(function (r) { return r.json(); }).then(function (room) {
      if (room && room.id) {
        if (!lastRooms.some(function (r) { return r.id === room.id; })) {
          lastRooms.push({ id: room.id, name: room.name, is_direct: true, other_user_id: userId });
        }
        openRoom(room.id, room.name || name);
        renderSideLists();
      }
    }).catch(function () { /* ignore */ });
  }

  // ----- @mention autocomplete: users, groups (@g:), roles (@r:, issue chats) -----
  function initMentions(input, list) {
    if (!input || !list) { return; }

    input.addEventListener('input', function () {
      var upToCaret = input.value.slice(0, input.selectionStart);
      var m = upToCaret.match(/(?:^|\s)@g:([a-zA-Z0-9_-]*)$/);
      var type = m ? 'groups' : null;
      if (!m) {
        m = upToCaret.match(/(?:^|\s)@r:([a-zA-Z0-9_-]*)$/);
        type = m ? 'roles' : null;
        // roles are project-scoped: only meaningful in issue chats
        if (type === 'roles' && chatMode !== 'issue') { m = null; type = null; }
      }
      if (!m) {
        m = upToCaret.match(/(?:^|\s)@([a-zA-Z0-9_.-]*)$/);
        type = m ? 'users' : null;
      }
      clearTimeout(mentionTimer);
      if (!m) { list.style.display = 'none'; list.innerHTML = ''; return; }
      var q = m[1];
      var fullMatch = m[0];
      mentionTimer = setTimeout(function () {
        var url = cfg.chatUrl + '/users?q=' + encodeURIComponent(q);
        if (type === 'groups') { url = cfg.chatUrl + '/users?type=groups&q=' + encodeURIComponent(q); }
        if (type === 'roles') { url = cfg.chatUrl + '/users?type=roles&issue_id=' + activeId + '&q=' + encodeURIComponent(q); }
        fetch(url, { headers: { 'Accept': 'application/json' }, credentials: 'same-origin' })
          .then(function (r) { return r.json(); }).then(function (items) {
          list.innerHTML = '';
          items.slice(0, 6).forEach(function (u) {
            var opt = document.createElement('div');
            opt.className = 'rc-mention-opt';
            var prefix = type === 'groups' ? '@g:' : type === 'roles' ? '@r:' : '@';
            opt.innerHTML = avatarHtml(u.avatar, u.name, 'rc-avatar rc-avatar-sm') +
              '<span class="rc-item-name">' + escapeHtml(u.name) +
              ' <small>' + escapeHtml(prefix + u.login) + '</small></span>';
            opt.addEventListener('mousedown', function (e) {
              e.preventDefault();
              var selStart = input.selectionStart;
              var before = input.value.slice(0, selStart);
              before = before.slice(0, before.length - fullMatch.length) + prefix + u.login + ' ';
              input.value = before + input.value.slice(selStart);
              list.style.display = 'none';
              input.focus();
            });
            list.appendChild(opt);
          });
          list.style.display = items.length ? '' : 'none';
        }).catch(function () { /* ignore */ });
      }, 200);
    });
  }

  // ----- chat pane (right column) -----
  function setWidgetTitle(text, onlineUserId) {
    var t = widgetEl('rc-chat-title');
    if (!t) { return; }
    t.innerHTML = '';
    if (chatMode === 'room' && onlineUserId !== undefined) {
      var dot = document.createElement('span');
      dot.className = 'rc-online-dot lg' + (onlineSet[onlineUserId] ? ' on' : '');
      t.appendChild(dot);
    }
    t.appendChild(document.createTextNode(text));
  }

  function showPane(chatVisible) {
    var empty = widgetEl('rc-pane-empty');
    var chat = widgetEl('rc-pane-chat');
    if (empty) { empty.style.display = chatVisible ? 'none' : ''; }
    if (chat) { chat.style.display = chatVisible ? '' : 'none'; }
  }

  function resetMessagePane() {
    var box = widgetEl('rc-widget-messages');
    if (box) { box.innerHTML = ''; }
    activeLastId = 0;
    activeDate = '';
  }

  function openRoom(roomId, name) {
    chatMode = 'room';
    activeId = roomId;
    viewMode = 'main';
    var back = widgetEl('rc-thread-back');
    if (back) { back.style.display = 'none'; }
    resetMessagePane();
    var room = lastRooms.filter(function (r) { return r.id === roomId; })[0];
    setWidgetTitle(name || ('#' + roomId), room ? room.other_user_id : undefined);
    setIssueLink(0, false);
    showPane(true);
    updateMuteBtn();
    pollActive();
  }

  function setIssueLink(issueId, visible) {
    var link = widgetEl('rc-issue-link');
    if (!link) { return; }
    if (visible && issueId) {
      link.href = issueBase() + '/issues/' + issueId;
      link.style.display = '';
    } else {
      link.style.display = 'none';
    }
  }

  function openIssue(issueId) {
    chatMode = 'issue';
    activeId = issueId;
    viewMode = 'main';
    var back = widgetEl('rc-thread-back');
    if (back) { back.style.display = 'none'; }
    resetMessagePane();
    var iss = lastIssues.filter(function (i) { return i.id === issueId; })[0];
    setWidgetTitle(issueLabel + ' #' + issueId + (iss && iss.subject ? ' ' + iss.subject : ''));
    setIssueLink(issueId, true);
    showPane(true);
    updateMuteBtn();
    pollActive();
  }

  function setLauncherIcon(open) {
    var icon = document.getElementById('rc-launcher-icon');
    if (!icon) { return; }
    // Arrow points where the panel will go: pull out (‹) vs push back (›).
    icon.innerHTML = '<span class="rc-launcher-glyph">' + (open ? '&rsaquo;' : '&lsaquo;') + '</span>';
  }

  function setWidget(open) {
    widgetOpen = open;
    if (widget) { widget.style.display = open ? 'flex' : 'none'; }
    // Drawer mode: push page content left so the panel hides nothing.
    if (!pageMode) { document.body.classList.toggle('rc-chat-open', open); }
    setLauncherIcon(open);
    if (open) {
      showPane(chatMode !== 'none');
      renderSideLists();
      var issueId = issueIdOnPage();
      if (issueId && chatMode !== 'issue') {
        openIssue(issueId);
      }
    }
  }

  // ----- notification prefs / mute / leave -----
  function currentScope() {
    if (chatMode === 'room' && activeId) { return { type: 'room', id: activeId }; }
    if (chatMode === 'issue' && activeId) { return { type: 'issue', id: activeId }; }
    return null;
  }

  function isDirectRoom(roomId) {
    var rr = lastRooms.filter(function (x) { return x.id === roomId; })[0];
    return !!(rr && rr.is_direct);
  }

  function updateMuteBtn() {
    var btn = widgetEl('rc-mute-btn');
    if (!btn) { return; }
    var scope = currentScope();
    btn.style.display = scope ? '' : 'none';
    btn.innerHTML = scope && mutedSet[scope.type + ':' + scope.id] ? '&#128263;' : '&#128276;';
    var leave = widgetEl('rc-leave-btn');
    if (leave) {
      leave.style.display = scope && scope.type === 'room' && !isDirectRoom(scope.id) ? '' : 'none';
    }
  }

  function postChat(path, body) {
    return fetch(cfg.chatUrl + path, {
      method: 'POST',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      credentials: 'same-origin',
      body: 'authenticity_token=' + encodeURIComponent(csrf()) + (body ? '&' + body : '')
    }).then(function (r) { return r.json(); });
  }

  // ----- reactions -----
  function renderReactions(messageId, list, boxId) {
    var scope = document.getElementById(boxId || 'rc-widget-messages');
    if (!scope) { return; }
    var row = scope.querySelector('.rc-react-row[data-row="' + messageId + '"]');
    if (!row) { return; }
    row.querySelectorAll('.rc-react-chip').forEach(function (c) { c.remove(); });
    var addBtn = row.querySelector('.rc-react-add');
    var repliesBtn = row.querySelector('.rc-replies');
    (list || []).forEach(function (r) {
      var chip = document.createElement('button');
      chip.type = 'button';
      chip.className = 'rc-react-chip' + (r.mine ? ' mine' : '');
      var customName = /^:([a-zA-Z0-9_+-]+):$/.exec(r.emoji);
      if (customName && customEmojiUrls[customName[1]]) {
        chip.innerHTML = '<img class="rc-cemoji" src="' + escapeAttr(customEmojiUrls[customName[1]]) + '" alt=""> ' + r.count;
      } else {
        chip.textContent = r.emoji + ' ' + r.count;
      }
      if (r.users && r.users.length) { chip.title = r.users.join(', '); }
      chip.addEventListener('click', function (e) {
        e.preventDefault();
        toggleReaction(messageId, r.emoji);
      });
      row.insertBefore(chip, repliesBtn || addBtn);
    });
  }

  function applyReactions(reactions, boxId) {
    if (!reactions || !reactions.length) { return; }
    var byMsg = {};
    reactions.forEach(function (r) {
      (byMsg[r.message_id] = byMsg[r.message_id] || []).push(r);
    });
    Object.keys(byMsg).forEach(function (mid) { renderReactions(mid, byMsg[mid], boxId); });
  }

  function toggleReaction(messageId, emoji) {
    fetch(cfg.chatUrl + '/messages/' + messageId + '/reactions', {
      method: 'POST',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      credentials: 'same-origin',
      body: 'authenticity_token=' + encodeURIComponent(csrf()) + '&emoji=' + encodeURIComponent(emoji)
    }).then(function (r) { return r.json(); }).then(function (data) {
      if (data && data.reactions) { renderReactions(data.message_id, data.reactions); }
    }).catch(function () { /* ignore */ });
  }

  // ----- threads -----
  function threadEndpoint(rootId) {
    return cfg.chatUrl + '/messages/' + rootId + '/thread';
  }

  function setThreadButtons() {
    var split = viewMode === 'thread';
    var col = widgetEl('rc-pane-thread');
    if (col) { col.style.display = split ? 'flex' : 'none'; }
    var pane = document.getElementById('rc-pane');
    if (pane) { pane.classList.toggle('rc-split', split); }
  }

  function renderThreadMessage(m) {
    var box = widgetEl('rc-thread-messages');
    if (!box) { return; }
    if (box.querySelector('[data-id="' + m.id + '"]')) { return; }

    var day = (m.created_at || '').slice(0, 10);
    if (day && day !== threadDate) {
      threadDate = day;
      var sep = document.createElement('div');
      sep.className = 'rc-day-sep';
      sep.textContent = day;
      box.appendChild(sep);
    }

    var nearBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 80;
    var div = document.createElement('div');
    div.className = 'rc-message rc-m' + (m.mine ? ' mine' : '') + (m.parent_id ? ' rc-reply' : '');
    div.setAttribute('data-id', m.id);
    var content = linkify(escapeHtml(m.content).split('\n').join('<br>'));
    var inner =
      '<div class="rc-m-body">' +
      '<div class="rc-meta"><span class="rc-author">' + escapeHtml(m.author) +
      '</span> <span class="rc-time">' + escapeHtml(m.created_at) + '</span></div>' +
      '<div class="rc-content">' + content + '</div>' +
      '<div class="rc-react-row" data-row="' + m.id + '"><button type="button" class="rc-react-add" data-target="' + m.id + '">＋</button></div></div>';
    div.innerHTML = m.mine ? inner : (avatarHtml(m.avatar, m.author, 'rc-m-avatar') + inner);
    box.appendChild(div);
    if (nearBottom || m.mine) { box.scrollTop = box.scrollHeight; }
  }

  function openThread(rootId) {
    viewMode = 'thread';
    threadRootId = rootId;
    threadLastId = 0;
    threadDate = '';
    threadRootRendered = false;
    var box = widgetEl('rc-thread-messages');
    if (box) { box.innerHTML = ''; }
    showPane(true);
    setThreadButtons();
    updateMuteBtn();
    pollThread();
  }

  function closeThread() {
    viewMode = 'main';
    setThreadButtons();
  }

  function pollThread() {
    if (!widgetOpen || viewMode !== 'thread') { return; }
    var visible = document.visibilityState === 'visible';
    if (!visible) { return; }

    fetch(threadEndpoint(threadRootId) + '?since_id=' + threadLastId, {
      headers: { 'Accept': 'application/json' }, credentials: 'same-origin'
    }).then(function (r) { return r.json(); }).then(function (data) {
      var hadOther = false;
      if (data.root && !threadRootRendered) {
        threadRootRendered = true;
        renderThreadMessage(data.root);
        if (data.root.id > threadLastId) { threadLastId = data.root.id; }
      }
      (data.messages || []).forEach(function (m) {
        if (m.id > threadLastId) { threadLastId = m.id; }
        if (!m.mine) { hadOther = true; }
        renderThreadMessage(m);
      });
      if (hadOther) { beep(); }
      applyReactions(data.reactions, 'rc-thread-messages');
    }).catch(function () { /* ignore */ });
  }

  function pollActive() {
    if (!widgetOpen || chatMode === 'none') { return; }
    var visible = document.visibilityState === 'visible';
    if (!visible) { return; } // notification pipeline covers hidden tabs

    var url;
    if (chatMode === 'issue') {
      // read=1 only while the user can actually see the conversation.
      url = issueBase() + '/issues/' + activeId + '/chat/poll?since_id=' + activeLastId + '&read=1';
    } else {
      url = cfg.pollUrl + '?room_id=' + activeId + '&since_id=' + activeLastId;
    }

    fetch(url, { headers: { 'Accept': 'application/json' }, credentials: 'same-origin' })
      .then(function (r) { return r.json(); })
      .then(function (data) {
        var msgs = data.messages || [];
        if (msgs.length) {
          var hadOther = false;
          msgs.forEach(function (m) {
            if (m.id > activeLastId) { activeLastId = m.id; }
            if (!m.mine) { hadOther = true; }
            appendMessage(m, 'rc-widget-messages');
          });
          if (hadOther) { beep(); }
        }
        applyReactions(data.reactions);
      })
      .catch(function () { /* ignore transient errors */ });
  }

  function sendActive(content) {
    var endpoint;
    if (chatMode === 'issue') {
      endpoint = issueBase() + '/issues/' + activeId + '/chat/messages';
    } else if (chatMode === 'room') {
      endpoint = cfg.chatUrl + '/room/' + activeId + '/messages';
    } else {
      return null;
    }
    return fetch(endpoint, {
      method: 'POST',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
      credentials: 'same-origin',
      body: 'authenticity_token=' + encodeURIComponent(csrf()) + '&content=' + encodeURIComponent(content)
    }).then(function (r) { return r.json(); });
  }

  // ----- group creation (full-page hub only) -----
  function initNewGroupForm() {
    var details = widgetEl('rc-new-group');
    if (!details) { return; }
    var list = widgetEl('rc-group-members');
    var loaded = false;
    details.addEventListener('toggle', function () {
      if (details.open && !loaded) {
        loaded = true;
        fetch(cfg.chatUrl + '/users', { headers: { 'Accept': 'application/json' }, credentials: 'same-origin' })
          .then(function (r) { return r.json(); })
          .then(function (users) {
            if (!list) { return; }
            list.innerHTML = '';
            users.forEach(function (u) {
              var label = document.createElement('label');
              label.className = 'rc-group-member';
              var cb = document.createElement('input');
              cb.type = 'checkbox';
              cb.name = 'user_ids[]';
              cb.value = u.id;
              label.appendChild(cb);
              label.appendChild(document.createTextNode(' ' + u.name));
              list.appendChild(label);
            });
          }).catch(function () { /* ignore */ });
      }
    });
    var form = widgetEl('rc-new-group-form');
    if (!form) { return; }
    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var nameInput = form.querySelector('input[name=name]');
      var name = ((nameInput && nameInput.value) || '').trim();
      if (!name) { return; }
      var ids = [];
      if (list) {
        list.querySelectorAll('input[name="user_ids[]"]:checked').forEach(function (cb) { ids.push(cb.value); });
      }
      var body = 'authenticity_token=' + encodeURIComponent(csrf()) + '&name=' + encodeURIComponent(name);
      ids.forEach(function (id) { body += '&user_ids[]=' + encodeURIComponent(id); });
      fetch(cfg.chatUrl + '/rooms', {
        method: 'POST',
        headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
        credentials: 'same-origin',
        body: body
      }).then(function (r) { return r.json(); }).then(function (room) {
        if (room && room.id) {
          lastRooms.push({ id: room.id, name: room.name, is_direct: false });
          openRoom(room.id, room.name);
          renderSideLists();
          details.open = false;
        }
      }).catch(function () { /* ignore */ });
    });
  }

  // ----- emoji picker -----
  var UNICODE_EMOJIS = [
    '😀','😁','😂','🤣','😊','😍','😘','😎','🤔','😴','🙄','😭','😡','🥳','😱','🤗',
    '🤝','👍','👎','👌','✌️','🤞','👏','🙏','💪','🔥','✨','⭐','💯','🎉','🚀','✅',
    '❌','❓','❗','⚠️','💡','📌','📎','📝','📅','⏰','🕐','☕','🍕','🍰','🍺','🥤',
    '❤️','🧡','💛','💚','💙','💜','🖤','🤍','😄','😆','😉','😋','😜','🤪','😢','😤',
    '🐶','🐱','🦊','🐻','🐸','🐵','🐔','🐧','🐦','🦄','🐝','🦋','🐢','🐙','🦀','🐬',
    '👀','🧠','🫡','🤫','🤩','🥺','😇','🤠','👻','💀','🤖','🎃','☀️','🌈','🌙','❄️'
  ];

  function fetchCustomEmojis() {
    fetch(cfg.chatUrl + '/emojis', { headers: { 'Accept': 'application/json' }, credentials: 'same-origin' })
      .then(function (r) { return r.json(); })
      .then(function (list) {
        customEmojiUrls = {};
        (list || []).forEach(function (e) { customEmojiUrls[e.name] = e.url; });
      })
      .catch(function () { /* ignore */ });
  }

  function buildPicker() {
    var picker = widgetEl('rc-emoji-picker');
    if (!picker) { return; }
    picker.innerHTML = '';

    Object.keys(customEmojiUrls).sort().forEach(function (name) {
      var b = document.createElement('button');
      b.type = 'button';
      b.className = 'rc-emoji-item';
      b.title = ':' + name + ':';
      b.setAttribute('data-emoji', ':' + name + ':');
      b.innerHTML = '<img src="' + escapeAttr(customEmojiUrls[name]) + '" alt="">';
      b.addEventListener('click', function () {
        if (reactionTargetId) {
          var emo = b.getAttribute('data-emoji');
          toggleReaction(reactionTargetId, emo);
          emojiPop(reactionTargetId, emo);
          reactionTargetId = 0;
          hidePicker();
          return;
        }
        insertAtCursor(':' + name + ':');
        hidePicker();
      });
      picker.appendChild(b);
    });

    UNICODE_EMOJIS.forEach(function (ch) {
      var b = document.createElement('button');
      b.type = 'button';
      b.className = 'rc-emoji-item';
      b.textContent = ch;
      b.setAttribute('data-emoji', ch);
      b.addEventListener('click', function () {
        if (reactionTargetId) {
          toggleReaction(reactionTargetId, ch);
          emojiPop(reactionTargetId, ch);
          reactionTargetId = 0;
          hidePicker();
          return;
        }
        insertAtCursor(ch);
        hidePicker();
      });
      picker.appendChild(b);
    });
  }

  // Brief emoji balloon floating up over the message you just reacted to.
  function emojiPop(messageId, emoji) {
    var el = document.querySelector('#rc-widget-messages [data-id="' + messageId + '"], #rc-thread-messages [data-id="' + messageId + '"]');
    if (!el) { return; }
    var pop = document.createElement('span');
    pop.className = 'rc-emoji-pop';
    var customName = /^:([a-zA-Z0-9_+-]+):$/.exec(emoji);
    if (customName && customEmojiUrls[customName[1]]) {
      pop.innerHTML = '<img src="' + escapeAttr(customEmojiUrls[customName[1]]) + '" alt="">';
    } else {
      pop.textContent = emoji;
    }
    el.appendChild(pop);
    setTimeout(function () { pop.remove(); }, 900);
  }

  function insertAtCursor(text) {
    var input = widgetEl('rc-widget-input');
    if (!input) { return; }
    var start = input.selectionStart || 0;
    var end = input.selectionEnd || 0;
    input.value = input.value.slice(0, start) + text + input.value.slice(end);
    var pos = start + text.length;
    input.setSelectionRange(pos, pos);
    input.focus();
  }

  function hidePicker() {
    var picker = widgetEl('rc-emoji-picker');
    if (picker) { picker.style.display = 'none'; }
  }

  function initEmojiPicker() {
    var btn = widgetEl('rc-emoji-btn');
    var picker = widgetEl('rc-emoji-picker');
    if (!btn || !picker) { return; }
    btn.addEventListener('click', function (e) {
      e.preventDefault();
      if (picker.style.display === 'none') {
        buildPicker();
        picker.style.display = 'grid';
      } else {
        reactionTargetId = 0;
        picker.style.display = 'none';
      }
    });
    document.addEventListener('click', function (e) {
      if (picker.style.display !== 'none' &&
          !picker.contains(e.target) && e.target !== btn && !btn.contains(e.target) &&
          !e.target.closest('.rc-react-add')) {
        // Closing without picking cancels reaction mode.
        reactionTargetId = 0;
        picker.style.display = 'none';
      }
    });
  }

  // ----- draggable column dividers -----
  function initResizers() {
    var side = document.querySelector('.rc-side');
    var sideRes = widgetEl('rc-side-resizer');
    var threadCol = widgetEl('rc-pane-thread');
    var threadRes = widgetEl('rc-thread-resizer');

    function drag(resizer, onMove) {
      resizer.addEventListener('mousedown', function (e) {
        e.preventDefault();
        resizer.classList.add('rc-dragging');
        // No animations while dragging: the edge must follow the cursor exactly.
        document.body.classList.add('rc-resizing');
        document.body.style.cursor = 'col-resize';
        document.body.style.userSelect = 'none';
        function move(ev) { onMove(ev.clientX); }
        function up() {
          resizer.classList.remove('rc-dragging');
          document.body.classList.remove('rc-resizing');
          document.removeEventListener('mousemove', move);
          document.removeEventListener('mouseup', up);
          document.body.style.cursor = '';
          document.body.style.userSelect = '';
        }
        document.addEventListener('mousemove', move);
        document.addEventListener('mouseup', up);
      });
    }

    if (sideRes && side) {
      var savedSide = parseInt(localStorage.getItem('rc_side_width') || '0', 10);
      if (savedSide >= 170 && savedSide <= 420) { side.style.flexBasis = savedSide + 'px'; }
      drag(sideRes, function (x) {
        var rect = widget.getBoundingClientRect();
        var w = Math.min(Math.max(x - rect.left, 170), 420);
        side.style.flexBasis = w + 'px';
        localStorage.setItem('rc_side_width', String(w));
      });
    }
    if (threadRes && threadCol) {
      var savedThread = parseInt(localStorage.getItem('rc_thread_width') || '0', 10);
      if (savedThread >= 170) { threadCol.style.flexBasis = savedThread + 'px'; }
      drag(threadRes, function (x) {
        var rect = threadCol.parentElement.getBoundingClientRect();
        var w = Math.min(Math.max(rect.right - x, 170), rect.width - 200);
        threadCol.style.flexBasis = w + 'px';
        localStorage.setItem('rc_thread_width', String(w));
      });
    }

    // Whole drawer width (drag its left edge).
    var wRes = widgetEl('rc-widget-resizer');
    if (wRes && !pageMode) {
      var maxW = function () { return Math.floor(window.innerWidth * 0.9); };
      var applyW = function (w) {
        widget.style.width = w + 'px';
        document.documentElement.style.setProperty('--rc-panel-w', w + 'px');
        localStorage.setItem('rc_widget_width', String(w));
      };
      var savedW = parseInt(localStorage.getItem('rc_widget_width') || '0', 10);
      if (savedW >= 500 && savedW <= maxW()) {
        widget.style.width = savedW + 'px';
        document.documentElement.style.setProperty('--rc-panel-w', savedW + 'px');
      }
      drag(wRes, function (x) {
        var rect = widget.getBoundingClientRect();
        applyW(Math.min(Math.max(rect.right - x + 3, 500), maxW()));
      });
    }
  }

  function initWidget() {
    if (!widgetRoot || !widget) { return; }
    setLauncherIcon(false);
    if (pageMode) {
      widgetOpen = true;
      initNewGroupForm();
      var openRoomId = parseInt(widgetRoot.getAttribute('data-open-room-id') || '0', 10) || 0;
      if (openRoomId) { openRoom(openRoomId, ''); }
    }

    var launcher = widgetEl('rc-launcher');
    if (launcher) {
      launcher.addEventListener('click', function (e) {
        e.preventDefault();
        if (pageMode) {
          // On the hub the launcher collapses/expands the conversation column.
          var collapsed = widgetRoot.classList.toggle('rc-side-collapsed');
          setLauncherIcon(collapsed);
        } else {
          setWidget(!widgetOpen);
        }
      });
    }
    var backBtn = widgetEl('rc-thread-back');
    if (backBtn) {
      backBtn.addEventListener('click', function (e) {
        e.preventDefault();
        closeThread();
      });
    }
    var popoutBtn = widgetEl('rc-thread-popout');
    if (popoutBtn) {
      popoutBtn.addEventListener('click', function (e) {
        e.preventDefault();
        window.open(cfg.chatUrl + '/threads/' + threadRootId,
                    'rc_thread_' + threadRootId, 'width=460,height=640');
      });
    }
    var muteBtn = widgetEl('rc-mute-btn');
    if (muteBtn) {
      muteBtn.addEventListener('click', function (e) {
        e.preventDefault();
        var scope = currentScope();
        if (!scope) { return; }
        postChat('/mute', 'scope_type=' + scope.type + '&scope_id=' + scope.id).then(function (d) {
          if (d && d.muted !== undefined) {
            mutedSet[scope.type + ':' + scope.id] = d.muted;
            updateMuteBtn();
          }
        }).catch(function () { /* ignore */ });
      });
    }
    var leaveBtn = widgetEl('rc-leave-btn');
    if (leaveBtn) {
      leaveBtn.addEventListener('click', function (e) {
        e.preventDefault();
        if (!window.confirm(leaveConfirmText)) { return; }
        postChat('/rooms/' + activeId + '/leave').then(function () {
          lastRooms = lastRooms.filter(function (x) { return x.id !== activeId; });
          chatMode = 'none';
          activeId = 0;
          showPane(false);
          renderSideLists();
          updateMuteBtn();
        }).catch(function () { /* ignore */ });
      });
    }
    var prefSel = widgetEl('rc-pref-select');
    if (prefSel) {
      prefSel.addEventListener('change', function () {
        lastPref = prefSel.value;
        postChat('/prefs', 'level=' + encodeURIComponent(prefSel.value)).catch(function () { /* ignore */ });
      });
    }
    var mbox = widgetEl('rc-widget-messages');
    if (mbox) {
      mbox.addEventListener('click', function (e) {
        var chip = e.target.closest('.rc-replies');
        if (chip) {
          e.preventDefault();
          var parentId = parseInt(chip.getAttribute('data-parent'), 10);
          if (parentId) { openThread(parentId); }
          return;
        }
        var addBtn = e.target.closest('.rc-react-add');
        if (addBtn) {
          e.preventDefault();
          reactionTargetId = parseInt(addBtn.getAttribute('data-target'), 10) || 0;
          if (reactionTargetId) {
            var pk = widgetEl('rc-emoji-picker');
            if (pk) {
              buildPicker();
              pk.style.display = 'grid';
            }
          }
        }
      });
    }

    initSearch();
    initResizers();

    var form = widgetEl('rc-widget-form');
    var input = widgetEl('rc-widget-input');
    if (!form || !input) { return; }

    initMentions(input, widgetEl('rc-mention-list'));
    initEmojiPicker();

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var content = (input.value || '').trim();
      if (!content) { return; }
      input.value = '';
      widgetEl('rc-mention-list').style.display = 'none';
      var pending = sendActive(content);
      if (!pending) { return; }
      pending.then(function (m) {
        if (m && m.id) {
          if (m.id > activeLastId) { activeLastId = m.id; }
          appendMessage(m, 'rc-widget-messages');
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

    // Thread column: own input, autocomplete and reaction clicks.
    var tForm = widgetEl('rc-thread-form');
    var tInput = widgetEl('rc-thread-input');
    var tbox = widgetEl('rc-thread-messages');
    if (tbox) {
      tbox.addEventListener('click', function (e) {
        var addBtn = e.target.closest('.rc-react-add');
        if (addBtn) {
          e.preventDefault();
          reactionTargetId = parseInt(addBtn.getAttribute('data-target'), 10) || 0;
          var pk = widgetEl('rc-emoji-picker');
          if (reactionTargetId && pk) {
            buildPicker();
            pk.style.display = 'grid';
          }
        }
      });
    }
    if (tForm && tInput) {
      initMentions(tInput, widgetEl('rc-thread-mention-list'));

      tForm.addEventListener('submit', function (e) {
        e.preventDefault();
        var content = (tInput.value || '').trim();
        if (!content || viewMode !== 'thread') { return; }
        tInput.value = '';
        fetch(threadEndpoint(threadRootId), {
          method: 'POST',
          headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8' },
          credentials: 'same-origin',
          body: 'authenticity_token=' + encodeURIComponent(csrf()) + '&content=' + encodeURIComponent(content)
        }).then(function (r) { return r.json(); }).then(function (m) {
          if (m && m.id) {
            if (m.id > threadLastId) { threadLastId = m.id; }
            renderThreadMessage(m);
          }
        }).catch(function () { /* ignore */ });
      });

      tInput.addEventListener('keydown', function (e) {
        if (e.key === 'Enter' && !e.shiftKey) {
          e.preventDefault();
          if (tForm.requestSubmit) { tForm.requestSubmit(); }
          else { tForm.dispatchEvent(new Event('submit', { cancelable: true })); }
        }
      });
    }
  }

  function start() {
    requestDesktop();
    initChatPage();
    initWidget();
    fetchCustomEmojis();
    pollOnce();
    var interval = Math.max(3000, cfg.pollInterval || 8000);
    setInterval(pollOnce, interval);
    setInterval(pollActive, 3000);
    setInterval(pollThread, 3000);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }
})();
