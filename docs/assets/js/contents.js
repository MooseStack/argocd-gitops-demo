const contents = document.querySelector('#page-contents');
const headings = document.querySelectorAll('#main-content h2[id]');

if (contents && headings.length) {
  const list = contents.querySelector('ul');
  const links = [];
  for (const heading of headings) {
    const item = document.createElement('li');
    const link = document.createElement('a');
    link.href = `#${encodeURIComponent(heading.id)}`;
    link.textContent = heading.textContent;
    item.append(link);
    list.append(item);
    links.push(link);
  }
  contents.hidden = false;

  let activeLink;
  let pending = false;

  function updateCurrentSection() {
    pending = false;
    // Keep the current section selected until the next heading reaches
    // the reading area, including when scrolling through a long section.
    const readingLine = Math.min(128, window.innerHeight * 0.2);
    let current = 0;
    headings.forEach((heading, index) => {
      if (heading.getBoundingClientRect().top <= readingLine) current = index;
    });
    const link = links[current];
    if (link === activeLink) return;
    if (activeLink) activeLink.removeAttribute('aria-current');
    link.setAttribute('aria-current', 'location');
    activeLink = link;

    // Scroll only the desktop sidebar so the selected entry stays visible
    // without moving the document or taking keyboard focus.
    if (window.matchMedia('(min-width: 801px)').matches) {
      const sidebar = contents.closest('.docs-sidebar');
      const bounds = sidebar.getBoundingClientRect();
      const entry = link.getBoundingClientRect();
      if (entry.top < bounds.top) sidebar.scrollTop += entry.top - bounds.top;
      else if (entry.bottom > bounds.bottom) sidebar.scrollTop += entry.bottom - bounds.bottom;
    }
  }

  function scheduleUpdate() {
    if (pending) return;
    pending = true;
    window.requestAnimationFrame(updateCurrentSection);
  }

  window.addEventListener('scroll', scheduleUpdate, { passive: true });
  window.addEventListener('resize', scheduleUpdate);
  window.addEventListener('load', scheduleUpdate);
  updateCurrentSection();
}
