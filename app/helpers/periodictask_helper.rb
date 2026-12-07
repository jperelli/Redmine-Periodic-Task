module PeriodictaskHelper
  # REST API representation of a task, shared by the project list/detail and
  # the admin list. Related records follow Redmine core's `{id, name}` shape;
  # generated issues and attachments are only listed on request
  # (`include=issues,attachments`).
  def render_api_periodictask(api, task, last_run)
    api.id task.id
    render_api_periodictask_associations(api, task)
    api.subject task.subject
    api.description task.description
    api.interval_number task.interval_number
    api.interval_units task.interval_units
    api.array(:weekdays) { task.weekdays.each { |d| api.weekday d } }
    api.monthly_mode task.monthly_mode
    api.array(:month_weeks) { task.month_weeks.each { |w| api.month_week w } }
    api.weekend_adjustment task.weekend_adjustment
    api.set_start_date task.set_start_date
    api.due_date_number task.due_date_number
    api.due_date_units task.due_date_units
    api.estimated_hours task.estimated_hours
    api.done_ratio task.done_ratio
    api.parent_id task.parent_id
    api.checklists_template_id task.checklists_template_id
    api.array(:tags) { task.tag_names.each { |t| api.tag t } }
    render_api_periodictask_custom_fields(api, task)
    api.array(:watchers) do
      User.where(id: task.watcher_user_ids).sorted.each { |u| api.user(id: u.id, name: u.name) }
    end
    api.array(:rotation) { task.rotation_users.each { |u| api.user(id: u.id, name: u.name) } }
    if (next_user = task.next_rotation_user)
      api.rotation_next(id: next_user.id, name: next_user.name)
    end
    api.array(:subtasks) do
      task.subtasks.each { |row| render_api_periodictask_subtask(api, row) }
    end
    api.array(:relations) do
      task.relations.each { |row| api.relation(row.slice(*Periodictask::RELATION_KEYS)) }
    end
    api.if_previous_open task.if_previous_open
    if task.last_skipped_issue_id
      api.last_skipped_issue(id: task.last_skipped_issue_id)
      api.last_skipped_at task.last_skipped_at
    end
    api.is_active task.is_active
    api.ended task.ended?
    api.end_reason task.end_reason
    api.next_run_date task.next_run_date
    api.effective_next_run_date task.effective_next_run_date
    api.end_date task.end_date
    api.max_occurrences task.max_occurrences
    api.occurrences_count task.occurrences_count
    api.last_assigned_date task.last_assigned_date
    api.last_run last_run
    api.last_error task.last_error
    api.created_at task.created_at
    api.updated_at task.updated_at
    render_api_periodictask_issues(api, task) if include_in_api_response?('issues')
    return unless include_in_api_response?('attachments')

    api.array(:attachments) { task.attachments.each { |attachment| render_api_attachment(attachment, api) } }
  end

  def render_api_periodictask_associations(api, task)
    api.project(id: task.project_id, name: task.project.name) if task.project
    api.tracker(id: task.tracker_id, name: task.tracker.name) if task.tracker
    api.author(id: task.author_id, name: task.author.name) if task.author
    api.assigned_to(id: task.assigned_to_id, name: task.assigned_to.name) if task.assigned_to
    api.category(id: task.issue_category_id, name: task.issue_category.name) if task.issue_category
    api.fixed_version(id: task.fixed_version_id, name: task.fixed_version.name) if task.fixed_version
    if task.priority_id && (priority = api_issue_priorities[task.priority_id])
      api.priority(id: priority.id, name: priority.name)
    end
    return unless task.status_id && (status = api_issue_statuses[task.status_id])

    api.status(id: status.id, name: status.name)
  end

  def render_api_periodictask_custom_fields(api, task)
    values = task.custom_field_values.respond_to?(:to_h) ? task.custom_field_values.to_h : {}
    api.array(:custom_fields) do
      values.each do |id, value|
        field = api_issue_custom_fields[id.to_i]
        next unless field

        attrs = { id: field.id, name: field.name }
        attrs[:multiple] = true if field.multiple?
        api.custom_field(attrs) do
          if value.is_a?(Array)
            api.array(:value) { value.each { |v| api.value v if v.present? } }
          else
            api.value value
          end
        end
      end
    end
  end

  def render_api_periodictask_issues(api, task)
    api.array(:issues) do
      task.periodictask_issues.joins(:issue).order(created_at: :desc).each do |link|
        api.issue do
          api.id link.issue_id
          api.created_at link.created_at
        end
      end
    end
  end

  def api_issue_priorities
    @api_issue_priorities ||= IssuePriority.all.index_by(&:id)
  end

  def api_issue_statuses
    @api_issue_statuses ||= IssueStatus.all.index_by(&:id)
  end

  def api_issue_custom_fields
    @api_issue_custom_fields ||= IssueCustomField.all.index_by(&:id)
  end

  # Renders an icon + label using Redmine 6's sprite_icon when available, and
  # falls back to the plain label on Redmine 5, where the icon is supplied by
  # the link's `icon icon-*` CSS class instead.
  def periodictask_sprite_icon(name, label = nil, **)
    return sprite_icon(name, label, **) if respond_to?(:sprite_icon)

    label
  end

  # Localized label for an interval/due-date unit value (e.g. 'business_day').
  def periodictask_unit_label(value)
    Periodictask.interval_units_options.find { |(_, v)| v == value }&.first || value
  end

  # Human-readable schedule, e.g. "every 2 weeks on Monday, Wednesday" or
  # "each month on the 1st, 3rd Wednesday"; the single source for the list
  # and detail pages.
  def periodictask_schedule_description(task)
    periodictask_with_weekend_adjustment(periodictask_recurrence_description(task), task)
  end

  def periodictask_with_weekend_adjustment(description, task)
    return description unless task.weekend_adjusted?

    "#{description}, #{l(:"label_recurrence_weekend_adjustment_#{task.weekend_adjustment}")}"
  end

  def periodictask_recurrence_description(task)
    interval = periodictask_interval_label(task.interval_number, task.interval_units)
    weekdays = Periodictask.ordered_weekdays.select { |d| task.weekdays.include?(d) }.map { |d| day_name(d) }.join(', ')
    case task.interval_units
    when 'week'
      return interval if weekdays.blank?

      "#{interval} #{l(:label_recurrence_on_weekdays, weekdays: weekdays)}"
    when 'month'
      if task.monthly_weekday_mode? && weekdays.present? && task.month_weeks.any?
        ordinals = task.month_weeks.map { |n| l(:"label_recurrence_ordinal_#{n}") }.join(', ')
        "#{interval} #{l(:label_recurrence_on_month_weekdays, ordinals: ordinals, weekdays: weekdays)}"
      elsif task.next_run_date
        "#{interval} #{l(:label_recurrence_on_day_of_month, day: periodictask_display_time(task.next_run_date).day)}"
      else
        interval
      end
    else
      interval
    end
  end

  # The schedule description plus the time of day of the runs, e.g. "each month
  # on the 5th (or last) Friday at 09:00 AM"; the live sentence of the form.
  def periodictask_schedule_sentence(task, first_date)
    sentence = l(:label_recurrence_at_time, schedule: periodictask_recurrence_description(task),
                                            time: format_time(first_date, false))
    periodictask_with_weekend_adjustment(sentence, task)
  end

  # Chip for one upcoming occurrence: abbreviated weekday and date of the day the
  # task will actually run, the ISO 8601 timestamp (and the occurrence it was
  # moved from, when the working-day adjustment applied) as tooltip.
  def periodictask_run_chip(task, date, now = Time.current)
    effective = task.adjust_to_working_day(date)
    classes = ['periodictask-run-chip']
    title = periodictask_display_time(effective).iso8601
    if effective != date
      classes << 'periodictask-run-chip-moved'
      title = "#{title} (#{l(:label_weekend_adjustment_moved_from, date: format_time(date))})"
    end
    classes << 'periodictask-run-chip-overdue' if effective <= now
    content_tag(:span, periodictask_short_date(effective), class: classes.join(' '), title: title)
  end

  # "Fri 10/30/2026" in the user's zone and date format.
  def periodictask_short_date(time)
    display = periodictask_display_time(time)
    "#{::I18n.t('date.abbr_day_names')[display.wday]} #{format_date(display)}"
  end

  # Month grids: one table per month touched by the given occurrences (or by
  # the working days they were moved to), highlighting every run of those
  # months, not only the given ones.
  def periodictask_run_calendar(task, dates, today = User.current.today, now = Time.current)
    dates = periodictask_calendar_dates(task, dates, now)
    runs = dates.map { |d| periodictask_display_time(task.adjust_to_working_day(d)).to_date }
    moved = dates.map { |d| periodictask_display_time(d).to_date } - runs
    months = (runs + moved).map(&:beginning_of_month).uniq.sort
    working_days = Periodictask.working_days
    safe_join(months.map { |month| periodictask_month_grid(month, runs, moved, today, working_days) })
  end

  # +dates+ extended with every run up to the end of the last month they
  # touch; repeated while a run moved to a working day opens a further month.
  def periodictask_calendar_dates(task, dates, now)
    limit = periodictask_calendar_limit(task, dates)
    3.times do
      dates = task.upcoming_run_dates_through(limit, now)
      extended = periodictask_calendar_limit(task, dates)
      break if extended == limit

      limit = extended
    end
    dates
  end

  # End, in the display zone, of the last month touched by the occurrences or
  # by the working days they were moved to.
  def periodictask_calendar_limit(task, dates)
    periodictask_display_time(dates.flat_map { |d| [d, task.adjust_to_working_day(d)] }.max).end_of_month
  end

  def periodictask_month_grid(month, runs, moved, today, working_days)
    weekdays = Periodictask.ordered_weekdays
    first = month
    first -= 1 until first.wday == weekdays.first
    last = month.end_of_month
    last += 1 until last.wday == weekdays.last
    head = content_tag(:tr, safe_join(weekdays.map { |d| content_tag(:th, day_letter(d), title: day_name(d)) }))
    rows = (first..last).each_slice(7).map do |week|
      cells = week.map { |day| periodictask_calendar_cell(day, month, runs, moved, today, working_days) }
      content_tag(:tr, safe_join(cells))
    end
    content_tag(:table, class: 'periodictask-cal') do
      content_tag(:caption, "#{month_name(month.month)} #{month.year}") +
        content_tag(:thead, head) + content_tag(:tbody, safe_join(rows))
    end
  end

  def periodictask_calendar_cell(day, month, runs, moved, today, working_days)
    return content_tag(:td, '', class: 'periodictask-cal-other') if day.month != month.month

    classes = []
    classes << 'nwday' unless working_days.working_day?(day)
    classes << 'today' if day == today
    classes << 'periodictask-cal-run' if runs.include?(day)
    classes << 'periodictask-cal-moved' if moved.include?(day)
    content_tag(:td, day.day.to_s, class: classes.presence&.join(' '))
  end

  # "Ends on <date>" ("Ended on <date>" once reached) and/or "<n> of <max>
  # runs", or nil for a task that repeats forever.
  def periodictask_end_description(task)
    parts = []
    if task.end_date
      key = task.end_reason == 'ended_by_date' ? :label_ended_on_date : :label_ends_on_date
      parts << l(key, date: format_time(task.end_date))
    end
    if task.max_occurrences
      parts << l(:label_end_runs_progress, count: task.occurrences_count.to_i, max: task.max_occurrences)
    end
    parts.join(', ').presence
  end

  # The end condition as a note under the schedule text in the lists and on
  # the detail page; empty for a task that repeats forever.
  def periodictask_end_condition_note(task)
    text = periodictask_end_description(task)
    return if text.nil?

    content_tag(:em, text, class: 'info periodictask-end-condition')
  end

  # Localized label of the task's weekend_adjustment option.
  def periodictask_weekend_adjustment_label(task)
    l(:"label_weekend_adjustment_#{task.weekend_adjustment}")
  end

  # When the task will actually run: the stored occurrence, or the working day
  # it was moved to followed by the occurrence it was moved from.
  def periodictask_next_run_with_title(task)
    effective = task.effective_next_run_date
    html = periodictask_time_with_title(effective)
    return html if effective.blank? || effective == task.next_run_date

    moved_from = l(:label_weekend_adjustment_moved_from, date: format_time(task.next_run_date))
    safe_join([html, content_tag(:span, "(#{moved_from})", class: 'periodictask-moved-from')], ' ')
  end

  # "each week" / "every 3 weeks", pluralized per locale.
  def periodictask_interval_label(number, units)
    key = :"label_recurrence_every_#{units}"
    return "#{number} #{periodictask_unit_label(units)}" unless Periodictask::INTERVAL_UNITS.include?(units)

    l(key, count: number.to_i)
  end

  # Short name of an if_previous_open mode, e.g. "Skip this occurrence".
  def periodictask_if_previous_open_label(mode)
    l(:"label_if_previous_open_#{mode}")
  end

  # One-sentence explanation of an if_previous_open mode.
  def periodictask_if_previous_open_description(mode)
    l(:"label_if_previous_open_#{mode}_info")
  end

  # Options for the if_previous_open select.
  def periodictask_if_previous_open_options(selected)
    options = Periodictask::IF_PREVIOUS_OPEN_MODES.map { |mode| [periodictask_if_previous_open_label(mode), mode] }
    options_for_select(options, selected)
  end

  # Help icon linking to the if_previous_open document on GitHub.
  def periodictask_if_previous_open_help_link
    periodictask_recurrence_help_link(l(:label_if_previous_open_help), RedminePeriodictask::IF_PREVIOUS_OPEN_DOC_URL)
  end

  # "The run of <time> skipped ...: #123 was still open", shown above the
  # generated issues; the row for the run that created nothing.
  def periodictask_last_skipped_note(task)
    text = l(:text_periodictask_last_skipped, time: h(format_time(task.last_skipped_at)),
                                              issue: periodictask_issue_link(task.last_skipped_issue_id))
    safe_join([content_tag(:span, periodictask_sprite_icon('time'), class: 'icon-only icon-time'), ' ', text.html_safe])
  end

  # Help icon linking to a document on GitHub, the recurrence design by default.
  def periodictask_recurrence_help_link(title = l(:label_recurrence_help),
                                        url = RedminePeriodictask::RECURRENCE_DOC_URL)
    link_to periodictask_sprite_icon('help', title, icon_only: true), url,
            class: 'icon-only icon-help', title: title, target: '_blank', rel: 'noopener'
  end

  # Target version options: the project's open versions plus the task's own
  # one, so editing a task whose version has since been closed keeps it.
  def periodictask_version_options(versions, periodictask)
    version_options_for_select((versions + [periodictask.fixed_version]).compact.uniq, periodictask.fixed_version)
  end

  # "Ended (end date reached)" / "Ended (maximum number of runs reached)" /
  # "Disabled" / "Active": what the task is doing, as a row tooltip. Ended
  # wins over disabled: the task would not run either way, and the end
  # condition is what has to change first.
  def periodictask_status_label(periodictask)
    return l(:"label_#{periodictask.end_reason}") if periodictask.ended?

    periodictask.is_active? ? l(:field_active) : l(:label_disabled)
  end

  # Row classes for the lists: inactive rows are greyed, ended rows are greyed
  # and struck through like closed issues (see _row_styles).
  def periodictask_row_class(periodictask)
    classes = ['periodictask']
    classes << 'inactive' unless periodictask.is_active?
    classes << 'ended' if periodictask.ended?
    classes << cycle('odd', 'even')
    classes.join(' ')
  end

  # Why an ended task will not run again, next to its Active flag on the
  # detail page and in the form; nil while the task is not ended.
  def periodictask_ended_note(periodictask)
    return unless periodictask.ended?

    content_tag(:em, periodictask_status_label(periodictask), class: 'info periodictask-ended')
  end

  # Marker shown next to a task's subject in the lists when its last run failed;
  # the error message is the tooltip.
  def periodictask_error_icon(periodictask)
    return if periodictask.last_error.blank?

    periodictask_marker_icon('warning', 'icon-error', periodictask.last_error)
  end

  # Icon-only marker with a tooltip. Redmine 6+ needs the SVG sprite inside the
  # span (an empty `icon-*` span renders nothing since 7.0); Redmine 5 draws the
  # icon from the CSS class. Extra options (e.g. `size:`) go to sprite_icon.
  def periodictask_marker_icon(sprite, css_class, title, **)
    content_tag(:span, periodictask_sprite_icon(sprite, **), title: title, class: "icon-only #{css_class}")
  end

  # Assignee cell of the lists: with a rotation, who is up next; otherwise the
  # single assignee.
  def periodictask_assignee(task)
    return periodictask_rotation_next(task) if task.rotation?

    task.assigned_to ? link_to_principal(task.assigned_to) : '-'
  end

  def periodictask_fallback_assignee(task)
    task.assigned_to ? link_to_principal(task.assigned_to) : periodictask_default_assignee_label
  end

  # "Next: <user>" for a task with a rotation, the whole roster as tooltip.
  # When nobody in the rotation can be assigned issues anymore, says so and
  # names the fallback assignee instead.
  def periodictask_rotation_next(task)
    roster = task.rotation_users.map(&:name).join(', ')
    user = task.next_rotation_user
    if user
      content_tag(:span, l(:label_rotation_next, user: link_to_principal(user)).html_safe,
                  title: roster, class: 'periodictask-rotation-next')
    else
      content_tag(:span, l(:label_rotation_fallback, user: periodictask_fallback_assignee(task)).html_safe,
                  title: roster, class: 'periodictask-rotation-fallback')
    end
  end

  def periodictask_default_label(value)
    ["(#{l(:label_default)})", value].compact.join(' - ')
  end

  # "(Default)" plus a help icon explaining Redmine's default assignee rules,
  # shown when a task has no assignee configured.
  def periodictask_default_assignee_label
    help = periodictask_marker_icon('help', 'icon-help', l(:label_assigned_to_info))
    safe_join([periodictask_default_label(nil), help], ' ')
  end

  # Parses a wall-clock datetime (no offset) in the zone Redmine's format_time
  # uses for the current user: their preference when set, otherwise the
  # server's local zone.
  def periodictask_parse_time(value)
    zone = User.current.time_zone
    zone ? zone.parse(value) : Time.parse(value)
  end

  # +time+ in the zone Redmine's format_time uses for the current user.
  def periodictask_display_time(time)
    zone = User.current.time_zone
    zone ? time.in_time_zone(zone) : time.getlocal
  end

  # Value for the next_run_date / end_date datetime-local inputs, in the display zone.
  def periodictask_time_input_value(time)
    return if time.blank?

    periodictask_display_time(time).strftime('%Y-%m-%dT%H:%M')
  end

  # Zone name and its UTC offset as of now (DST included) shown next to the
  # next_run_date input, e.g. "(GMT+02:00 CEST) Bern". The abbreviation is
  # omitted when tzinfo only has a numeric one ("-03").
  def periodictask_time_zone_label
    zone = User.current.time_zone
    now = zone ? zone.now : Time.now
    abbreviation = now.zone unless now.zone.to_s.match?(/\A[+-]/)
    "(GMT#{[now.formatted_offset, abbreviation].compact.join(' ')}) #{zone&.name}".strip
  end

  # Formatted time for display, with the full ISO 8601 timestamp (including the
  # timezone offset) shown as a tooltip on hover.
  def periodictask_time_with_title(time)
    return '-' if time.blank?

    content_tag(:span, format_time(time), title: time.iso8601)
  end

  # What the calendar recurrence rule of a staged import expresses that the
  # periodic task cannot, one line per warning; "-" when it maps fully.
  def periodictask_import_warnings(import)
    warnings = import.warnings.to_a
    return '-' if warnings.empty?

    lines = warnings.map do |warning|
      l(:"warning_periodictask_import_#{warning['key']}", part: warning['part'])
    end
    safe_join(lines, tag.br)
  end

  # Link to the parent issue, falling back to a plain "#id" when the issue is
  # missing or not visible, and "-" when no parent is set.
  def periodictask_parent_link(task)
    return '-' if task.parent_id.blank?

    periodictask_issue_link(task.parent_id)
  end

  # Localized [label, value] pairs for the relation type select, in Redmine's order.
  def periodictask_relation_type_options
    IssueRelation::TYPES.sort_by { |_, v| v[:order] }.map { |key, v| [l(v[:name]), key] }
  end

  def periodictask_relation_type_label(relation_type)
    type = IssueRelation::TYPES[relation_type.to_s]
    type ? l(type[:name]) : relation_type.to_s
  end

  # [label, value] pairs for the relation target select: a fixed issue number
  # or the issue generated by the previous run.
  def periodictask_relation_target_options
    [[l(:label_issue), 'issue'], [l(:label_relation_previous_issue), Periodictask::RELATION_PREVIOUS_ISSUE]]
  end

  # Target of a relation template on the detail page: the previous-issue
  # label or a link to the fixed issue.
  def periodictask_relation_target(row)
    return l(:label_relation_previous_issue) if Periodictask.previous_issue_relation?(row)

    periodictask_issue_link(row['issue_id'])
  end

  # Link to a related issue, falling back to a plain "#id" when the issue is
  # missing or not visible.
  def periodictask_issue_link(issue_id)
    issue = Issue.visible.find_by(id: issue_id)
    issue ? link_to_issue(issue) : "##{issue_id}"
  end

  # Initial set of users shown as checkboxes in the watchers picker:
  # the already-selected watchers plus the project's assignable watchers
  # (only when the list is short enough), mirroring Redmine's issue form.
  # Scalars as attributes (XML) / keys (JSON), as before lists were stored.
  def render_api_periodictask_subtask(api, row)
    api.subtask(row.slice(*Periodictask::SUBTASK_SCALAR_KEYS)) do
      Periodictask::SUBTASK_LIST_KEYS.each do |key|
        api.array(key) { Array(row[key]).each { |id| api.id id } } if row[key].present?
      end
      next if row['custom_field_values'].blank?

      fields = CustomField.where(id: row['custom_field_values'].keys).index_by(&:id)
      api.array(:custom_fields) do
        row['custom_field_values'].each do |id, value|
          api.custom_field(id: id.to_i, name: fields[id.to_i]&.name) do
            value.is_a?(Array) ? api.array(:value) { value.each { |v| api.value v } } : api.value(value)
          end
        end
      end
    end
  end

  # Issue custom fields of the project as inputs of subtask +index+, each
  # tagged with the trackers it applies to so the form can hide the others.
  def periodictask_subtask_custom_fields(index, row)
    prefix = "periodictask[subtasks][#{index}]"
    id = "periodictask_subtasks_#{index}_custom_field_values"
    issue = Issue.new(project: @project)
    values = row['custom_field_values'] || {}
    safe_join(@project.all_issue_custom_fields.map do |field|
      value = CustomFieldValue.new(custom_field: field, customized: issue,
                                   value: values.fetch(field.id.to_s, field.default_value))
      # Brackets of the field name are not valid in the input id.
      html = custom_field_tag_with_label(prefix, value).to_str.gsub("#{prefix}_custom_field_values_", "#{id}_")
      content_tag(:p, html.html_safe, class: 'periodictask-subtask-custom-field',
                                      data: { tracker_ids: field.tracker_ids.join(' ') })
    end)
  end

  # Members that can watch a subtask, plus the ones already picked.
  def periodictask_subtask_watcher_checkboxes(index, row)
    ids = Array(row['watcher_user_ids'])
    users = (@project.principals.assignable_watchers.to_a + User.where(id: ids).to_a).uniq.sort
    safe_join(users.map do |user|
      content_tag(:label, check_box_tag("periodictask[subtasks][#{index}][watcher_user_ids][]", user.id,
                                        ids.include?(user.id), id: nil) + " #{user}",
                  class: 'floating')
    end)
  end

  # Label/value pairs of the fields a subtask sets, for the task page.
  def periodictask_subtask_attributes(row)
    estimated = row['estimated_hours'].presence &&
                "#{format_hours(row['estimated_hours'].to_f)} #{l(:label_estimated_hours_after)}"
    units = Periodictask.interval_units_options.to_h(&:reverse)
    due = row['due_date_number'].presence && "#{row['due_date_number']} #{units[row['due_date_units'] || 'day']}"
    watchers = User.where(id: row['watcher_user_ids']).sorted.map { |u| link_to_principal(u) }
    files = @periodictask.attachments.where(id: row['attachment_ids']).map { |a| link_to_attachment(a) }
    [
      [l(:field_is_private), row['is_private'] && l(:general_text_Yes)],
      [l(:field_status), IssueStatus.find_by(id: row['status_id'])&.name],
      [l(:label_priority), IssuePriority.find_by(id: row['priority_id'])&.name],
      [l(:field_assigned_to), (user = Principal.find_by(id: row['assigned_to_id'])) && link_to_principal(user)],
      [l(:field_category), IssueCategory.find_by(id: row['issue_category_id'])&.name],
      [l(:field_fixed_version), (version = Version.find_by(id: row['fixed_version_id'])) && link_to_version(version)],
      [l(:label_set_start_date), row['set_start_date'] && l(:general_text_Yes)],
      [l(:label_due_date), due],
      [l(:label_estimated_hours), estimated],
      [l(:field_done_ratio), row['done_ratio'].presence && "#{row['done_ratio']} %"],
      [l(:label_watchers), watchers.any? && safe_join(watchers, ', ')],
      [l(:label_tags), row['tag_list']],
      [l(:label_attachment_plural), files.any? && safe_join(files, ', ')]
    ] + periodictask_subtask_custom_field_attributes(row)
  end

  def periodictask_subtask_custom_field_attributes(row)
    values = row['custom_field_values'] || {}
    issue = Issue.new(project: @project)
    IssueCustomField.where(id: values.keys).sorted.map do |field|
      value = values[field.id.to_s]
      [field.name, value.present? && periodictask_custom_value(field, issue, value)]
    end
  end

  # show_value without its visibility check: it hides values of issues the
  # user cannot see, and +issue+ is a placeholder with no author or assignee.
  def periodictask_custom_value(field, issue, value)
    custom_value = CustomFieldValue.new(custom_field: field, customized: issue, value: value)
    formatted = field.format.formatted_custom_value(self, custom_value, true)
    formatted.nil? || formatted.is_a?(String) ? formatted : format_object(formatted)
  end

  def users_for_new_periodictask_watchers(periodictask)
    users = User.where(id: periodictask.watcher_user_ids, status: User::STATUS_ACTIVE).to_a
    assignable_watchers = periodictask.project.principals.assignable_watchers.limit(21)
    users += assignable_watchers.sort if assignable_watchers.size <= 20
    users.uniq
  end

  def checklist_plugin_installed?
    Periodictask.checklists_plugin_installed?
  end

  def template_options_for_select(project = nil, selected_id = nil)
    scoped = ChecklistTemplate.visible
    scoped = scoped.in_project_and_global(project) if project.present?
    templates = scoped.eager_load(:category).to_a
    uncategorized = templates.select { |x| x.category.nil? }
    without_category = uncategorized.map { |x| [x.name, x.id, { 'data-template-items' => x.template_items }] }
    with_category = templates.select(&:category)
    options_for_select(
      [[l(:label_select_template), '']] + without_category,
      selected: selected_id
    ) +
      grouped_options_for_select(
        with_category.group_by { |x| x.category.try(:name) }
        .map { |k, v| [k, v.map { |x| [x.name, x.id, { 'data-template-items' => x.template_items }] }] },
        selected: selected_id
      )
  end
end
