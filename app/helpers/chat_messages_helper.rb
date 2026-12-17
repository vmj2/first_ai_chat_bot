require "rdoc"
require "rdoc/markdown"
require "rdoc/markup/to_html"

module ChatMessagesHelper
  ASSISTANT_MARKDOWN_TAGS = %w[p br strong b em i ul ol li code pre blockquote h1 h2 h3 h4 h5 h6 hr].freeze

  def assistant_markdown(text)
    parser = RDoc::Markdown.new(RDoc::Markdown::DEFAULT_EXTENSIONS - [:html])
    html = parser.parse(text.to_s).accept(RDoc::Markup::ToHtml.new(output_decoration: false))
    sanitize(html, tags: ASSISTANT_MARKDOWN_TAGS, attributes: [])
  end
end
