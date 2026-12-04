const contents = document.querySelector('#page-contents');
const headings = document.querySelectorAll('#main-content h2[id]');

if (contents && headings.length) {
  const list = contents.querySelector('ul');
  for (const heading of headings) {
    const item = document.createElement('li');
    const link = document.createElement('a');
    link.href = `#${encodeURIComponent(heading.id)}`;
    link.textContent = heading.textContent;
    item.append(link);
    list.append(item);
  }
  contents.hidden = false;
}
