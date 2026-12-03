module ApplicationHelper
  # A nav link that marks itself as the current page for styling and screen readers.
  def nav_link_to(name, path, active: current_page?(path))
    link_to name, path, class: "nav-link", aria: { current: ("page" if active) }
  end

  # A small colored dot plus the source's name, e.g. for legends and table headers.
  def source_tag(source, label: HealthData.source_label(source))
    tag.span(class: "source-tag source-#{source.to_s.dasherize}") do
      tag.span("", class: "source-dot", aria: { hidden: true }) + label
    end
  end

  def time_ago_tag(time)
    return tag.span("never", class: "muted") if time.nil?

    tag.time("#{time_ago_in_words(time)} ago", datetime: time.iso8601, title: l(time, format: :long))
  end
end
