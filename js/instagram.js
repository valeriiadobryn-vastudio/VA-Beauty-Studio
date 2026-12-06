// Instagram gallery: shows the latest posts of @va_beauty_studio__.
// The feed (JSON) comes from Behold (behold.so), which refreshes it from Instagram.
// It is only downloaded when the visitor scrolls near the gallery, to save
// the monthly view allowance and keep the page fast.
// If the feed is down or over its monthly limit, our own stored photos are shown
// instead, so the gallery is never empty.
(() => {
  const section = document.getElementById("gallery");
  const grid = document.getElementById("instaGrid");
  if (!section || !grid) return;

  const feedUrl = (section.dataset.feed || "").trim();
  const altText = section.dataset.alt || "Instagram";
  const MAX = 6;

  // Backup: real photos from our Instagram posts, stored on the site
  const BACKUP = [
    { mediaUrl: "/img/ig/p1.jpg", permalink: "https://www.instagram.com/reel/DfoR_NSojYF/", mediaType: "VIDEO" },
    { mediaUrl: "/img/ig/p2.jpg", permalink: "https://www.instagram.com/p/DcT1kFuDF2I/", mediaType: "CAROUSEL_ALBUM" },
    { mediaUrl: "/img/ig/p3.jpg", permalink: "https://www.instagram.com/reel/DcRVHl0MY4_/", mediaType: "VIDEO" },
    { mediaUrl: "/img/ig/p4.jpg", permalink: "https://www.instagram.com/reel/DcOwJGiMLgo/", mediaType: "VIDEO" },
    { mediaUrl: "/img/ig/p5.jpg", permalink: "https://www.instagram.com/reel/DbjF1JbswVd/", mediaType: "VIDEO" },
    { mediaUrl: "/img/ig/p6.jpg", permalink: "https://www.instagram.com/p/DbdxKAujJSo/", mediaType: "CAROUSEL_ALBUM" }
  ];

  const pickImage = (p) => {
    const s = p.sizes || {};
    const best = (s.medium && s.medium.mediaUrl) || (s.small && s.small.mediaUrl) || (s.large && s.large.mediaUrl);
    if (best) return best;
    return p.mediaType === "VIDEO" ? (p.thumbnailUrl || p.mediaUrl) : (p.mediaUrl || p.thumbnailUrl);
  };

  const render = (posts) => {
    const items = posts.filter((p) => p && p.permalink && pickImage(p)).slice(0, MAX);
    if (!items.length) return false;
    grid.innerHTML = "";
    items.forEach((p) => {
      const a = document.createElement("a");
      a.className = "insta-item";
      a.href = p.permalink;
      a.target = "_blank";
      a.rel = "noopener";
      const img = document.createElement("img");
      img.src = pickImage(p);
      img.loading = "lazy";
      img.decoding = "async";
      img.width = 300;
      img.height = 300;
      const caption = (p.prunedCaption || p.caption || "").replace(/\s+/g, " ").trim();
      img.alt = caption ? caption.slice(0, 120) : altText;
      // If a live Instagram image fails to load, switch the whole grid to the backup
      if (posts !== BACKUP) img.addEventListener("error", showBackup, { once: true });
      a.appendChild(img);
      if (p.mediaType === "VIDEO") a.classList.add("is-video");
      if (p.mediaType === "CAROUSEL_ALBUM") a.classList.add("is-album");
      grid.appendChild(a);
    });
    grid.hidden = false;
    grid.dataset.source = posts === BACKUP ? "backup" : "live";
    return true;
  };

  function showBackup() {
    if (grid.dataset.source === "backup") return;
    render(BACKUP);
  }

  const load = async () => {
    render(BACKUP); // show our photos right away; swapped for live posts if the feed answers
    if (!feedUrl) return;
    try {
      const ctrl = "AbortController" in window ? new AbortController() : null;
      const timer = ctrl ? setTimeout(() => ctrl.abort(), 6000) : null;
      const res = await fetch(feedUrl, ctrl ? { signal: ctrl.signal } : undefined);
      if (timer) clearTimeout(timer);
      if (!res.ok) throw new Error(res.status);
      const data = await res.json();
      if (!render(Array.isArray(data) ? data : (data.posts || []))) showBackup();
    } catch (e) {
      showBackup(); // feed down, slow or over its limit: show our stored photos
    }
  };

  if ("IntersectionObserver" in window) {
    const io = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) { io.disconnect(); load(); }
    }, { rootMargin: "400px 0px" });
    io.observe(section);
  } else {
    load();
  }
})();
