class ShareExtensionPreprocessor {
  run({ completionFunction }) {
    // Extract meta tags and document title for shared web URLs.
    const metas = {
      title: document.title,
    };

    const metaElements = document.querySelectorAll("meta");
    for (const meta of metaElements) {
      const name = meta.getAttribute("name") || meta.getAttribute("property");
      const content = meta.getAttribute("content");

      if (name && content) {
        metas[name] = content;
      }
    }

    completionFunction({
      baseURI: document.baseURI,
      meta: JSON.stringify(metas),
    });
  }
}
var ExtensionPreprocessingJS = new ShareExtensionPreprocessor();
