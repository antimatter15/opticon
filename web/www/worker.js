// www.opticon.observer and www.getopticon.app: a permanent redirect to the same page without the www., on https.
export default {
  fetch(request) {
    const url = new URL(request.url);
    url.hostname = url.hostname.replace(/^www\./, '');
    url.protocol = 'https:';
    return Response.redirect(url.toString(), 301);
  },
};
