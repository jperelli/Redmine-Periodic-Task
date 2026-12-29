# Redmine 6 includes acts_as_attachable into ApplicationRecord; Redmine 5
# (Rails 6.1) has no ApplicationRecord and patches ActiveRecord::Base instead.
class Periodictask < (defined?(ApplicationRecord) ? ApplicationRecord : ActiveRecord::Base)
  include Redmine::I18n
  extend Redmine::I18n

  belongs_to :project
  belongs_to :author, class_name: 'User', foreign_key: 'author_id', optional: true
  belongs_to :assigned_to, class_name: 'Principal', foreign_key: 'assigned_to_id', optional: true
  belongs_to :tracker, optional: true
  belongs_to :issue_category, class_name: 'IssueCategory', foreign_key: 'issue_category_id', optional: true
  belongs_to :fixed_version, class_name: 'Version', foreign_key: 'fixed_version_id', optional: true
  belongs_to :last_skipped_issue, class_name: 'Issue', foreign_key: 'last_skipped_issue_id', optional: true
  has_many :periodictask_issues, dependent: :delete_all
  has_many :issues, through: :periodictask_issues
  # Files attached to the template, copied onto every generated issue. The
  # :periodictask permission covers viewing, adding and deleting them.
  acts_as_attachable view_permission: :periodictask,
                     edit_permission: :periodictask,
                     delete_permission: :periodictask
  attribute :custom_field_values, :json
  attribute :watcher_user_ids, :json, default: []
  attribute :subtasks, :json, default: []
  attribute :relations, :json, default: []
  attribute :weekdays, :json, default: []
  attribute :month_weeks, :json, default: []
  attribute :rotation_ids, :json, default: []

  # A subtask stores the issue fields of the task's own template, except the
  # parent, rotation and subtasks; plus is_private and attachment_ids (files
  # of the task that are also attached to the subtask).
  SUBTASK_SCALAR_KEYS = %w[tracker_id is_private subject description status_id priority_id assigned_to_id
                           issue_category_id fixed_version_id set_start_date due_date_number due_date_units
                           estimated_hours done_ratio checklists_template_id tag_list].freeze
  SUBTASK_LIST_KEYS = %w[watcher_user_ids attachment_ids].freeze
  SUBTASK_KEYS = (SUBTASK_SCALAR_KEYS + SUBTASK_LIST_KEYS + %w[custom_field_values]).freeze
  SUBTASK_FORM_KEYS = [*SUBTASK_SCALAR_KEYS, { tag_list: [], watcher_user_ids: [], attachment_ids: [],
                                               custom_field_values: {},
                                               custom_fields: [:id, :value, { value: [] }] }].freeze
  RELATION_KEYS = %w[relation_type issue_id delay].freeze
  # Stored in a relation's issue_id instead of a number: the target is the
  # issue this task generated on its previous run.
  RELATION_PREVIOUS_ISSUE = 'previous_issue'.freeze
  # The form posts the target kind separately from the issue number.
  RELATION_FORM_KEYS = (RELATION_KEYS + %w[target]).freeze

  # Identity, ownership and the outcome of past runs belong to the source task;
  # everything else (including the end condition) describes the template and
  # is worth copying. A copied rotation starts over from its first user.
  COPY_EXCLUDED_ATTRIBUTES = %w[id project_id author_id created_at updated_at last_error occurrences_count
                                last_skipped_issue_id last_skipped_at rotation_index].freeze

  # The schedule a calendar recurrence rule maps onto, and the active flag:
  # what an imported item carries besides its subject and description (see
  # PeriodictaskImport).
  IMPORT_ATTRIBUTES = %w[interval_number interval_units weekdays month_weeks monthly_mode
                         next_run_date end_date max_occurrences is_active].freeze

  # Subtask templates: array of hashes with SUBTASK_KEYS, each becoming a child
  # issue of the generated issue. Accepts an array or an index-keyed hash as
  # posted by the form; blank rows are dropped.
  def subtasks
    Array(super).map { |s| s.to_h.stringify_keys.slice(*SUBTASK_KEYS) }
  end

  def subtasks=(value)
    rows = self.class.normalize_rows(value, SUBTASK_KEYS + %w[custom_fields])
    super(rows.filter_map { |row| self.class.normalize_subtask(row).presence })
  end

  # Casts a subtask row from the form or the API and drops its blank values,
  # so only what differs from the defaults is stored. Blank custom fields are
  # kept, so they do not get the field's default.
  def self.normalize_subtask(row)
    if (fields = row.delete('custom_fields'))
      row['custom_field_values'] ||= Array(fields).to_h { |f| f.to_h.stringify_keys.values_at('id', 'value') }
    end
    row['estimated_hours'] = row['estimated_hours'].to_hours if row['estimated_hours'].is_a?(String)
    %w[is_private set_start_date].each { |key| row[key] = true if ActiveModel::Type::Boolean.new.cast(row.delete(key)) }
    row.delete('due_date_units') if row['due_date_number'].blank?
    row['tag_list'] = normalize_tag_names(row['tag_list']).join(', ') if row.key?('tag_list')
    SUBTASK_LIST_KEYS.each { |key| row[key] = normalize_user_ids(row[key]) if row.key?(key) }
    row['custom_field_values'] = normalize_custom_field_values(row['custom_field_values'])
    row = row.reject { |k, v| k == 'custom_field_values' ? v.empty? : v.blank? }
    row.except('custom_field_values').empty? ? {} : row
  end

  def self.normalize_custom_field_values(value)
    value = value.to_unsafe_h if value.respond_to?(:to_unsafe_h)
    return {} unless value.respond_to?(:to_h)

    value.to_h.each_with_object({}) do |(id, v), values|
      v = v.is_a?(Array) ? v.map { |x| x.to_s.strip }.reject(&:blank?) : v.to_s.strip
      values[id.to_s] = v
    end
  end

  # Related issue templates: array of hashes with RELATION_KEYS, each becoming
  # an IssueRelation from the generated issue to an existing issue, or to the
  # previously generated one when issue_id is RELATION_PREVIOUS_ISSUE.
  def relations
    Array(super).map { |r| r.to_h.stringify_keys.slice(*RELATION_KEYS) }
  end

  def relations=(value)
    rows = self.class.normalize_rows(value, RELATION_FORM_KEYS).map do |row|
      row['issue_id'] = RELATION_PREVIOUS_ISSUE if row.delete('target') == RELATION_PREVIOUS_ISSUE
      row
    end
    super(rows.reject { |row| row['issue_id'].blank? && row['delay'].blank? })
  end

  def self.previous_issue_relation?(row)
    row['issue_id'].to_s == RELATION_PREVIOUS_ISSUE
  end

  def self.normalize_rows(value, keys)
    value = value.to_unsafe_h if value.respond_to?(:to_unsafe_h)
    value = value.values if value.is_a?(Hash)
    Array(value).filter_map do |row|
      row = row.to_unsafe_h if row.respond_to?(:to_unsafe_h)
      next unless row.respond_to?(:to_h)

      row = row.to_h.stringify_keys.slice(*keys)
      row.transform_values! { |v| v.is_a?(String) ? v.strip.presence : v }
      row
    end
  end

  # Weekdays (0 = Sunday .. 6 = Saturday, as Time#wday) the task recurs on when
  # the interval unit is 'week', or monthly in 'weekday' mode. Empty means the
  # plain "every N weeks" behaviour.
  def weekdays
    self.class.normalize_selection(super, WEEKDAYS)
  end

  def weekdays=(value)
    super(self.class.normalize_selection(value, WEEKDAYS))
  end

  # Ordinal occurrences (1 = first .. 5 = fifth) of the selected weekdays within
  # each month, for monthly 'weekday' mode. A fifth occurrence that does not
  # exist in a month resolves to the last one.
  def month_weeks
    self.class.normalize_selection(super, MONTH_WEEKS)
  end

  def month_weeks=(value)
    super(self.class.normalize_selection(value, MONTH_WEEKS))
  end

  # 'day_of_month' (same calendar day as the anchor, the historical behaviour)
  # or 'weekday' (selected ordinals x selected weekdays).
  def monthly_mode
    value = super
    MONTHLY_MODES.include?(value) ? value : MONTHLY_MODES.first
  end

  def monthly_weekday_mode?
    interval_units == 'month' && monthly_mode == 'weekday'
  end

  # 'none' (run on the computed date), 'next_working_day' or
  # 'previous_working_day': where a run that falls on one of Redmine's
  # non-working days is moved to. The stored occurrence is never moved, only
  # the moment it runs (see effective_next_run_date).
  def weekend_adjustment
    value = super
    WEEKEND_ADJUSTMENTS.include?(value) ? value : WEEKEND_ADJUSTMENTS.first
  end

  def weekend_adjusted?
    weekend_adjustment != WEEKEND_ADJUSTMENTS.first
  end

  def self.normalize_selection(value, allowed)
    normalize_integers(value).select { |v| allowed.include?(v) }.sort
  end

  def watcher_user_ids
    self.class.normalize_user_ids(super)
  end

  def watcher_user_ids=(value)
    super(self.class.normalize_user_ids(value))
  end

  # Users the generated issues are assigned to in turn, in this order. Empty
  # means every issue goes to assigned_to.
  def rotation_ids
    self.class.normalize_user_ids(super)
  end

  def rotation_ids=(value)
    super(self.class.normalize_user_ids(value))
  end

  def self.normalize_user_ids(value)
    normalize_integers(value).select(&:positive?)
  end

  # Distinct integers out of form / API input (strings, blanks, duplicates).
  def self.normalize_integers(value)
    Array(value).filter_map { |v| Integer(v.to_s, 10, exception: false) }.uniq
  end

  # Position in rotation_ids of the user the next issue goes to, always within
  # the list even after members were removed from it.
  def rotation_index
    ids = rotation_ids
    ids.empty? ? 0 : super.to_i % ids.size
  end

  def rotation?
    rotation_ids.any?
  end

  # Members of the project a rotation can be made of: users (no groups) who
  # are active and hold a role that allows assignment.
  def rotation_candidates
    self.class.rotation_candidates(project)
  end

  def self.rotation_candidates(project)
    return [] unless project

    project.assignable_users.select { |p| p.is_a?(User) }
  end

  # The rotation users in list order, including the ones no longer assignable
  # so the UI can point them out. Deleted users are dropped.
  def rotation_users
    ids = rotation_ids
    users = User.where(id: ids).index_by(&:id)
    ids.filter_map { |uid| users[uid] }
  end

  # The user the next generated issue goes to: the one at rotation_index, or
  # the first assignable one after it. Nil when the rotation is empty or none
  # of its users can be assigned issues in the project anymore.
  def next_rotation_user
    ids = rotation_ids
    return if ids.empty?

    assignable = rotation_candidates.index_by(&:id)
    ids.rotate(rotation_index).filter_map { |uid| assignable[uid] }.first
  end

  # Moves the rotation past the user +issue+ went to, so the next run picks
  # the following one. Rotation users passed over because they are no longer
  # assignable are logged. Leaves the position alone when the issue went to
  # the fallback assignee. The caller persists the task.
  def advance_rotation(issue)
    ids = rotation_ids
    return if ids.empty?

    position = ids.index(issue.assigned_to_id)
    skipped = position ? ids.rotate(rotation_index).take_while { |uid| uid != issue.assigned_to_id } : ids
    skipped.each do |uid|
      Rails.logger.warn "Periodictask ##{id}: rotation skipped user ##{uid}, not assignable in project ##{project_id}"
    end
    return unless position

    self.rotation_index = (position + 1) % ids.size
  end

  # Tags are stored as a comma-separated string (the format the RedmineUP Tags
  # plugin itself uses for `Issue#tag_list=`). Accepts a string or an array.
  def tag_list=(value)
    write_attribute :tag_list, self.class.normalize_tag_names(value).join(', ').presence
  end

  def tag_names
    self.class.normalize_tag_names(tag_list)
  end

  def self.normalize_tag_names(value)
    Array(value).flat_map { |v| v.to_s.split(',') }.map(&:strip).reject(&:blank?).uniq
  end

  # True when a tagging plugin (RedmineUP Tags or the older redmine_tags) has
  # patched Issue with acts_as_taggable, whichever plugin id it registers under.
  def self.tags_plugin_installed?
    Issue.method_defined?(:tag_list=) && Issue.respond_to?(:available_tags)
  end

  # True when the redmine_checklists plugin is registered and its template
  # model is loaded, so checklists can be copied onto generated issues.
  def self.checklists_plugin_installed?
    Redmine::Plugin.all.any? { |p| p.id == :redmine_checklists } && Object.const_defined?('ChecklistTemplate')
  end

  # Tracker the generated issues will use: the configured one or the project's first.
  def effective_tracker
    tracker || project&.trackers&.first
  end

  # % Done is only usable when Redmine takes it from the issue field (not from
  # the status) and the tracker has it enabled in its core fields.
  def done_ratio_enabled?
    Issue.use_field_for_done_ratio? && effective_tracker.present? &&
      effective_tracker.core_fields.include?('done_ratio')
  end

  # Accept "h:mm" / "1h30" / decimal input like Redmine's issue estimated time.
  def estimated_hours=(hours)
    write_attribute :estimated_hours, (hours.is_a?(String) ? (hours.to_hours || hours) : hours)
  end

  after_initialize do |task|
    if task.new_record?
      task.interval_number ||= 1
      task.interval_units ||= INTERVAL_UNITS.first
    end
  end

  validates :interval_number, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :interval_units, presence: true
  validates :done_ratio, inclusion: { in: 0..100 }, allow_nil: true
  validates :max_occurrences, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :if_previous_open, inclusion: { in: ->(_task) { IF_PREVIOUS_OPEN_MODES } }
  validate :validate_subtasks_and_relations
  after_save :remap_subtask_attachments, if: -> { @attachment_copies }
  validate :validate_recurrence
  validate :validate_end_condition
  before_validation :clear_irrelevant_recurrence_options
  before_validation :keep_rotation_position
  before_validation { self.if_previous_open = IF_PREVIOUS_OPEN_MODES.first if if_previous_open.blank? }

  # is_active is the user's switch; ended? is the schedule's: the end
  # condition has been reached. The scheduler needs both (runnable); either
  # kind of task keeps its schedule and can still be run by hand.
  scope :active, -> { where(is_active: true) }
  scope :not_ended, lambda {
    where('(end_date IS NULL OR next_run_date IS NULL OR next_run_date <= end_date)')
      .where('(max_occurrences IS NULL OR occurrences_count < max_occurrences)')
  }
  scope :runnable, -> { active.not_ended }

  # Tasks whose stored occurrence may already be due at +now+ once the weekend
  # adjustment is applied: a previous-working-day move brings a run forward by
  # at most MAX_WORKING_DAY_SHIFT days. Check due_by? on each result.
  scope :possibly_due, ->(now) { where('next_run_date <= ?', now + MAX_WORKING_DAY_SHIFT) }

  scope :accessible, lambda {
    if User.current.allowed_to?(:periodictask, nil, global: true)
      all
    else
      where('1 = 0')
    end
  }

  # Tasks of the projects where +user+ may manage periodic tasks (module
  # enabled, project active); offered as values of the issue list filter.
  scope :visible, lambda { |user = User.current|
    joins(:project).where(Project.allowed_to_condition(user, :periodictask))
  }

  # Shown where the task stands for itself: issue list group headers, CSV/PDF.
  def to_s
    subject.to_s
  end

  INTERVAL_UNITS = %w[day business_day week month year].freeze
  WEEKDAYS = (0..6).to_a.freeze
  MONTH_WEEKS = (1..5).to_a.freeze
  MONTHLY_MODES = %w[day_of_month weekday].freeze
  WEEKEND_ADJUSTMENTS = %w[none next_working_day previous_working_day].freeze
  # Redmine keeps at least one working day per week, so a move to the nearest
  # working day never spans more than six days.
  MAX_WORKING_DAY_SHIFT = 6.days

  # What a due run does when the issue generated by the previous run is still
  # open: create another one anyway, skip this occurrence, close the previous
  # issue first, or wait and restart the schedule from its closing day.
  IF_PREVIOUS_OPEN_MODES = %w[create skip close_previous after_completion].freeze

  # Date macros, optionally suffixed with a day offset: **DAY-1** renders the
  # component of the date N days before the run, **MONTH+10** N days after it.
  # Offsets shift the whole date, so **DAY-1**/**MONTH-1**/**YEAR-1** yields
  # yesterday even across a month or year boundary.
  DATE_MACRO = /\*\*(DAY|WEEKISO_YEAR|WEEKISO|WEEK|QUARTER|MONTHNAME|MONTH|YEAR)([+-]\d{1,4})?\*\*/

  # Macros for the week or month before/after the run, as [shift, component].
  # Each one has a year companion because the year of the shifted instant is
  # not always the year of the run (**PREVIOUS_MONTH** in January), and ISO
  # weeks belong to the ISO week-based year (%G), which differs from the
  # calendar year around New Year.
  SHIFTED_MACROS = {
    'NEXT_WEEK' => [1.week, 'WEEK'], 'NEXT_WEEK_YEAR' => [1.week, 'YEAR'],
    'NEXT_WEEKISO' => [1.week, 'WEEKISO'], 'NEXT_WEEKISO_YEAR' => [1.week, 'WEEKISO_YEAR'],
    'NEXT_MONTH' => [1.month, 'MONTH'], 'NEXT_MONTHNAME' => [1.month, 'MONTHNAME'],
    'NEXT_MONTH_YEAR' => [1.month, 'YEAR'],
    'PREVIOUS_MONTH' => [-1.month, 'MONTH'], 'PREVIOUS_MONTHNAME' => [-1.month, 'MONTHNAME'],
    'PREVIOUS_MONTH_YEAR' => [-1.month, 'YEAR']
  }.freeze
  SHIFTED_MACRO = /\*\*(#{SHIFTED_MACROS.keys.sort_by { |k| -k.length }.join('|')})\*\*/

  # "#id" of the issue generated by the previous run, or by the N-th last run
  # with **PREVIOUS_ISSUE-N**; blank while there is none.
  PREVIOUS_ISSUE_MACRO = /\*\*PREVIOUS_ISSUE(?:-([1-9]\d{0,3}))?\*\*/

  # First day of the week (as Time#wday) following Redmine's display setting,
  # falling back to the current language's default like Redmine's calendar.
  def self.first_weekday
    start = Setting.start_of_week.to_i
    start = ::I18n.t(:general_first_day_of_week, default: '1').to_i unless [1, 6, 7].include?(start)
    start % 7
  end

  def self.week_start_day
    Date::DAYNAMES[first_weekday].downcase.to_sym
  end

  # The seven weekdays starting on first_weekday, the order to display them in.
  def self.ordered_weekdays
    first = first_weekday
    WEEKDAYS.map { |i| (first + i) % 7 }
  end

  # Localized [label, value] pairs for select inputs.
  # Built per call so labels reflect the current user's locale instead of
  # being frozen to the boot-time default locale.
  def self.interval_units_options
    [
      [l(:label_unit_day), 'day'],
      [l(:label_unit_business_day), 'business_day'],
      [l(:label_unit_week), 'week'],
      [l(:label_unit_month), 'month'],
      [l(:label_unit_year), 'year']
    ]
  end

  def self.weekend_adjustment_options
    WEEKEND_ADJUSTMENTS.map { |value| [l(:"label_weekend_adjustment_#{value}"), value] }
  end

  # Working-day calculator honouring Redmine's non-working days setting.
  def self.working_days
    RedminePeriodictask::WorkingDays.new
  end

  # Whether +user+ may see the task (and its attachments) in its project.
  def visible?(user = User.current)
    project.present? && user.allowed_to?(:periodictask, project)
  end

  # Takes over the schedule and issue template of another task, leaving the
  # project and author of this one untouched.
  def copy_from(source)
    self.attributes = source.attributes.except(*COPY_EXCLUDED_ATTRIBUTES)
    self
  end

  # Attaches copies of +source+'s files to this (unsaved) task; they are
  # persisted together with it, like Redmine's issue copy does.
  # The files picked for subtasks are switched to the copies once saved.
  def copy_attachments_from(source)
    @attachment_copies = source.attachments.to_h { |attachment| [attachment.id, attachment.copy(container: self)] }
    self.attachments = @attachment_copies.values
    self
  end

  # Copies the template's attachments onto the persisted +issue+ as records of
  # its own (same author/description; the file on disk is shared and
  # reference-counted by Redmine, as with an issue copy). Returns the error
  # messages of the files that could not be copied; the issue itself is kept.
  def copy_attachments_to(issue, files = attachments)
    return [] unless issue.persisted?

    files.each_with_object([]) do |attachment, errors|
      error = copy_attachment_error(attachment, issue)
      errors << l(:error_attachment_copy_failed, filename: attachment.filename, error: error) if error
    end
  end

  # Builds the issue template from an existing issue, leaving the schedule
  # untouched. The status is not taken over: an existing issue is often
  # closed, while the generated ones should start in the tracker's default.
  def copy_from_issue(issue, nested: true)
    self.subject = issue.subject
    self.description = issue.description
    self.tracker_id = issue.tracker_id
    self.priority_id = issue.priority_id
    self.issue_category_id = issue.category_id
    self.fixed_version_id = issue.fixed_version_id
    self.assigned_to_id = issue.assigned_to_id
    self.parent_id = issue.parent_id
    self.estimated_hours = issue.estimated_hours
    self.done_ratio = issue.done_ratio if issue.done_ratio.to_i.positive?
    self.custom_field_values = issue.visible_custom_field_values.to_h { |v| [v.custom_field_id.to_s, v.value] }
    self.watcher_user_ids = issue.watcher_user_ids
    self.tag_list = issue.tag_list if self.class.tags_plugin_installed?
    self.checklists_template_id = self.class.checklist_template_matching(issue)&.id
    return self unless nested

    self.subtasks = self.class.subtasks_from_issue(issue)
    self.relations = self.class.relations_from_issue(issue)
    self
  end

  # The child issues of +issue+ as subtask templates. Subtasks are created
  # public and in the task's project, so private children and children in
  # other projects are left out.
  def self.subtasks_from_issue(issue)
    issue.children.visible.where(is_private: false, project_id: issue.project_id).reorder(:id).map do |child|
      task = new(project: child.project).copy_from_issue(child, nested: false)
      # New issues cannot target a closed or locked version.
      task.fixed_version_id = nil unless child.fixed_version&.open?
      task.attributes.slice(*SUBTASK_KEYS)
    end
  end

  # The relations of +issue+ to visible issues, seen from +issue+ (a
  # `blocked by #5` stays `blocked by #5`). copied_to/copied_from describe
  # the source issue only and are left out.
  def self.relations_from_issue(issue)
    issue.relations.filter_map do |relation|
      type = relation.relation_type_for(issue)
      other = relation.other_issue(issue)
      next if %w[copied_to copied_from].include?(type) || !other&.visible?

      { 'relation_type' => type, 'issue_id' => other.id.to_s, 'delay' => relation.delay }
    end
  end

  # The checklist template whose items are exactly the checklist of +issue+,
  # so an issue created from a template maps back to it. Nil when the plugin
  # is missing, the issue has no checklist or it was edited since.
  def self.checklist_template_matching(issue)
    return unless checklists_plugin_installed? && issue.respond_to?(:checklists)

    subjects = issue.checklists.map { |item| item.subject.to_s.strip }
    return if subjects.empty?

    ChecklistTemplate.in_project_and_global(issue.project).find do |template|
      template.template_items.to_s.split("\n").map(&:strip) == subjects
    end
  end

  def generate_issue(now = Time.current)
    return unless project.try(:active?)

    local_now = User.current.convert_time_to_user_timezone(now)

    # Copy subject and description and replace variables
    subj = parse_macro(subject.try(:dup), local_now)
    desc = parse_macro(description.try(:dup), local_now)

    issue = Issue.new(project_id: project_id,
                      tracker_id: effective_tracker.try(:id),
                      category_id: issue_category_id, parent_id: parent_id,
                      assigned_to_id: next_rotation_user&.id || assigned_to_id, author_id: author_id,
                      subject: subj, description: desc)
    issue.fixed_version_id = fixed_version_id if fixed_version_id.present?
    issue.priority_id = priority_id if priority_id.present?
    issue.status_id = status_id if status_id.present?
    issue.done_ratio = done_ratio if done_ratio.present? && done_ratio_enabled?
    issue.start_date ||= local_now.to_date if set_start_date?
    if due_date_number
      units = (due_date_units || 'day').downcase
      # Count the offset from the issue's start date when it was set, otherwise from now.
      base = set_start_date? && issue.start_date ? issue.start_date.to_time : local_now
      issue.due_date = if units == 'business_day'
                         self.class.working_days.add_working_days(base.to_date, due_date_number.to_i)
                       else
                         due_date_number.send(units).since(base)
                       end
    end
    issue.estimated_hours = estimated_hours

    fill_checklists issue
    fill_tags issue
    fill_custom_fields issue

    issue
  end

  # Records that +issue+ was generated by this periodic task, so it shows up
  # in the run history on the detail page. Ignored if already recorded.
  def record_generated_issue(issue)
    return unless issue&.persisted?

    periodictask_issues.create(issue_id: issue.id) unless periodictask_issues.exists?(issue_id: issue.id)
  end

  # Everything that needs the generated issue to be persisted first: watchers,
  # attachments, subtasks, relations, the run history and the rotation
  # position. Returns the error messages of the attachments/subtasks/
  # relations that could not be created (the issue itself is kept).
  def complete_generated_issue(issue, now = Time.current)
    fill_watchers(issue)
    record_generated_issue(issue)
    advance_rotation(issue)
    copy_attachments_to(issue) + create_subtasks(issue, now) + create_relations(issue)
  end

  # Persists what a scheduled run changed: schedule, occurrence count, skip,
  # rotation position, last error. Only scheduler-owned columns move, on a
  # task the user saved valid, so the form validations do not apply; one of
  # them (end date after next run) is exactly what the last run before the
  # end date makes false.
  def save_run!
    save!(validate: false)
  end

  # Creates a child issue per subtask template under +issue+. Returns error messages.
  def create_subtasks(issue, now = Time.current)
    return [] unless issue.persisted?

    local_now = User.current.convert_time_to_user_timezone(now)
    subtasks.each_with_object([]) do |row, errors|
      template = subtask_template(row, issue)
      child = template.generate_issue(now)
      child.tracker_id = template.tracker_id
      child.subject = parse_macro(row['subject'].to_s.dup, local_now, issue)
      child.description = parse_macro(row['description'].to_s.dup, local_now, issue).presence
      child.is_private = true if row['is_private']
      child.parent_issue_id = issue.id
      if child.save
        template.fill_watchers(child)
        record_generated_issue(child)
        errors.concat(copy_attachments_to(child, attachments.where(id: row['attachment_ids'])))
      else
        errors << "#{l(:label_subtask_plural)} \"#{row['subject']}\": #{child.errors.full_messages.join(', ')}"
      end
    end
  end

  # An unsaved task holding the issue fields of the subtask +row+, so that the
  # child of +parent+ is generated like the task's own issue. Tracker and
  # assignee default to the parent's.
  def subtask_template(row, parent)
    task = self.class.new(project: project, author_id: parent.author_id)
    task.attributes = row.except('is_private', 'subject', 'description', 'attachment_ids')
    task.tracker_id ||= parent.tracker_id
    task.assigned_to_id ||= parent.assigned_to_id
    task
  end

  # Creates an IssueRelation from +issue+ to each configured issue. A relation
  # to the previous generated issue is skipped while there is none (first
  # run). Returns error messages.
  def create_relations(issue)
    return [] unless issue.persisted?

    relations.each_with_object([]) do |template, errors|
      if self.class.previous_issue_relation?(template)
        target = previous_generated_issue(1, issue)
        next unless target

        label = "#{l(:label_relation_previous_issue)} ##{target.id}"
      else
        target = Issue.visible.find_by(id: template['issue_id'])
        label = "##{template['issue_id']}"
      end
      relation = IssueRelation.new
      relation.issue_from = issue
      relation.issue_to = target
      relation.relation_type = template['relation_type']
      relation.delay = template['delay'].presence
      relation.init_journals(User.current)
      next if relation.save

      errors << "#{l(:label_related_issues)} #{label}: #{relation.errors.full_messages.join(', ')}"
    end
  end

  # Issues previously generated by this task that still exist, newest first.
  # The join with the issues table transparently excludes deleted issues.
  def created_issues
    issues.reorder(created_on: :desc, id: :desc)
  end

  # Time of the last issue generated by each of +tasks+, keyed by task id
  # (the "Last run" column of the task lists and the API).
  def self.last_run_dates(tasks)
    PeriodictaskIssue.where(periodictask_id: tasks.map(&:id)).group(:periodictask_id).maximum(:created_at)
  end

  # The issue created by the latest run (not the subtasks generated under it),
  # or nil when none was generated or it has since been deleted.
  def last_generated_issue
    ids = periodictask_issues.pluck(:issue_id)
    return if ids.empty?

    Issue.where(id: ids).where('parent_id IS NULL OR parent_id NOT IN (?)', ids)
         .order(created_on: :desc, id: :desc).first
  end

  # The last generated issue when it is still open and the task's mode cares.
  def open_previous_issue
    return if if_previous_open == 'create'

    issue = last_generated_issue
    issue if issue && !issue.closed?
  end

  # skip and after_completion leave the previous issue alone and create nothing.
  def waits_for_previous_issue?
    %w[skip after_completion].include?(if_previous_open)
  end

  # Closes +issue+ and the subtasks this task generated under it, adding
  # +notes+ as a journal, with the first closed status the workflow offers the
  # current user (else the tracker's first closed status, else any). Returns
  # error messages; an issue Redmine does not let anyone close (blocked, or
  # with open subtasks from elsewhere) is reported rather than forced.
  def close_generated_issue(issue, notes = nil)
    errors = issues.where(parent_id: issue.id).flat_map { |child| close_generated_issue(child, notes) }
    return errors if issue.reload.closed?

    status = closing_status_for(issue)
    return errors << "##{issue.id}: #{issue.transition_warning.presence || l(:error_no_closed_status)}" if status.nil?

    issue.init_journal(User.current, notes)
    issue.status = status
    errors << "##{issue.id}: #{issue.errors.full_messages.join(', ')}" unless issue.save
    errors
  end

  def closing_status_for(issue)
    return unless issue.closable?

    (issue.new_statuses_allowed_to(User.current) + Array(issue.tracker&.issue_statuses) + IssueStatus.sorted.to_a)
      .find(&:is_closed?)
  end

  def record_skip(issue, now = Time.current)
    self.last_skipped_issue_id = issue.id
    self.last_skipped_at = now
  end

  def clear_skip
    self.last_skipped_issue_id = nil
    self.last_skipped_at = nil
  end

  # The main issues generated by this task (not the subtasks created under
  # them), most recently generated first. +current+, the issue of the run in
  # progress, is left out once it has been recorded.
  def previous_generated_issues(current = nil)
    return Issue.none if new_record?

    generated = PeriodictaskIssue.where(periodictask_id: id).select(:issue_id)
    scope = issues.where(parent_id: nil).or(issues.where.not(parent_id: generated))
    scope = scope.where.not(id: current.id) if current&.persisted?
    scope.reorder("#{PeriodictaskIssue.table_name}.created_at DESC, #{PeriodictaskIssue.table_name}.id DESC")
  end

  # The issue generated +offset+ runs ago (1 = the previous run), or nil.
  def previous_generated_issue(offset = 1, current = nil)
    previous_generated_issues(current).offset(offset - 1).first
  end

  def fill_watchers(issue)
    return unless issue.persisted?

    User.where(id: watcher_user_ids).find_each { |user| issue.add_watcher(user) }
  end

  # Journal action explaining why the schedule has run its course, or nil
  # while it has not: the next run falls after end_date, or max_occurrences
  # scheduled runs have created their issue. A run scheduled exactly at
  # end_date still happens. Derived, not stored: the task is ended for as
  # long as its end condition says so, whatever is_active is, and resumes
  # once the end date is moved or the maximum raised (see not_ended).
  def end_reason
    if max_occurrences.present? && occurrences_count >= max_occurrences
      'ended_by_count'
    elsif end_date.present? && next_run_date.present? && next_run_date > end_date
      'ended_by_date'
    end
  end

  def ended?
    end_reason.present?
  end

  # Scheduled runs still to come under max_occurrences, nil when unlimited.
  def runs_left
    max_occurrences - occurrences_count.to_i if max_occurrences.present?
  end

  # Whether the scheduler will pick the task up: switched on and not ended.
  def runnable?
    is_active? && !ended?
  end

  # Records a create/update/delete in the activity log. Called from the
  # controller (not a model callback) so the scheduler's own writes to
  # next_run_date / last_error are not logged as user edits.
  def log_activity(action, user = User.current)
    PeriodictaskJournal.create!(
      periodictask_id: id,
      project_id: project_id,
      user_id: user&.id,
      action: action,
      subject: subject,
      created_on: Time.current
    )
  end

  # Earliest occurrence of the schedule after +now+. next_run_date is the
  # anchor (first run, time of day and cadence origin); when blank, +now+ is
  # the anchor and may itself be returned. Occurrences are derived from the
  # anchor rather than from +now+ so late scheduler runs do not drift.
  def get_next_run_date(now = Time.current)
    next_occurrence(next_run_date || now, now)
  end

  # after_completion: the schedule restarts from the day the previous issue
  # was closed, keeping the task's time of day, so the next run is the first
  # occurrence after that day (closed on Monday 15:37, daily at 10:00 ->
  # Tuesday 10:00). Without a next_run_date to take the time of day from,
  # +closed_at+ itself is the anchor.
  def next_run_date_after_completion(closed_at)
    return next_occurrence(closed_at, closed_at.end_of_day) if next_run_date.nil?

    closed_at = closed_at.in_time_zone(next_run_date.time_zone)
    next_occurrence(at_anchor_time(closed_at.to_date, next_run_date), closed_at.end_of_day)
  end

  # The next +count+ run dates: the stored next_run_date (or, when blank, the
  # first date matching the recurrence from +now+) followed by the occurrences
  # the scheduler would move to after each run. Missed runs collapse into the
  # next future one, like the scheduler does. Stops at the end condition: no
  # date after end_date, no more than the runs left of max_occurrences.
  # Computed on a copy of the task, nothing is persisted. Empty when the
  # recurrence is incomplete or invalid, or the task is ended.
  def upcoming_run_dates(count = 5, now = Time.current)
    return [] unless count.to_i.positive?

    walk_run_dates(now) { |dates, _next_date| dates.size < count }
  end

  # Same walk, but every run date up to +limit+ (the first one always), so a
  # calendar can show all the runs of the months it displays. Capped at +max+
  # dates to bound the work for dense schedules.
  def upcoming_run_dates_through(limit, now = Time.current, max = 400)
    walk_run_dates(now) { |dates, next_date| dates.size < max && next_date <= limit }
  end

  # The moment the scheduler runs the stored occurrence: next_run_date itself,
  # or the nearest working day (at the same time of day) when the task moves
  # runs off non-working days. Nil when there is no next_run_date.
  def effective_next_run_date
    adjust_to_working_day(next_run_date)
  end

  def due_by?(now)
    next_run_date.present? && effective_next_run_date <= now
  end

  # +time+ moved to the nearest working day per weekend_adjustment, keeping
  # its time of day; unchanged when it already is a working day.
  def adjust_to_working_day(time)
    return time if time.blank? || !weekend_adjusted?

    date = time.to_date
    working_days = self.class.working_days
    adjusted = if weekend_adjustment == 'next_working_day'
                 working_days.next_working_date(date)
               else
                 working_days.previous_working_date(date)
               end
    adjusted == date ? time : at_anchor_time(adjusted, time)
  end

  private

  # First occurrence of the schedule derived from +anchor+ that is due after
  # +now+ (see due?).
  def next_occurrence(anchor, now)
    units = interval_units.downcase
    val = anchor
    if units == 'business_day'
      next_business_day_occurrence(val, now)
    elsif units == 'week' && weekdays.any?
      next_weekday_occurrence(val, now)
    elsif monthly_weekday_mode? && weekdays.any? && month_weeks.any?
      next_monthly_weekday_occurrence(val, now)
    else
      next_interval_occurrence(val, now, units)
    end
  end

  # anchor + k * N units for the smallest k that is due. The interval length
  # of months and years is an average, so the estimated k is checked against
  # the real calendar and bumped until the occurrence is due.
  def next_interval_occurrence(anchor, now, units)
    interval = interval_number.send(units)
    steps = [((now - anchor) / interval).floor, 0].max
    loop do
      candidate = anchor + (interval_number * steps).send(units)
      return candidate if due?(candidate, now)

      steps += 1
    end
  end

  # Run dates from the stored next_run_date (or the first occurrence from
  # +now+) on, appending the occurrence the scheduler would move to after each
  # run while the block accepts it and the end condition allows it. Works on
  # a copy of the task.
  def walk_run_dates(now)
    return [] unless recurrence_computable? && !ended?

    preview = dup
    first = next_run_date || preview.get_next_run_date(now)
    return [] if past_end_date?(first)

    dates = [first]
    loop do
      break if runs_left && dates.size >= runs_left

      preview.next_run_date = dates.last
      next_date = preview.get_next_run_date([dates.last, now].max)
      break if past_end_date?(next_date) || !yield(dates, next_date)

      dates << next_date
    end
    dates
  end

  def past_end_date?(time)
    end_date.present? && time > end_date
  end

  # A schedule can be walked when the interval is a positive number of a known
  # unit and, in monthly weekday mode, ordinals and weekdays are selected.
  def recurrence_computable?
    return false unless interval_number.to_i.positive? && INTERVAL_UNITS.include?(interval_units.to_s.downcase)

    !monthly_weekday_mode? || (weekdays.any? && month_weeks.any?)
  end

  # When the rotation list is edited, the user who was up next stays up next
  # if still listed; otherwise the rotation starts over from the first user.
  def keep_rotation_position
    return if new_record? || !rotation_ids_changed? || rotation_index_changed?

    previous = self.class.normalize_user_ids(rotation_ids_was)
    unless previous.empty?
      in_turn = previous.rotate(rotation_index_was.to_i % previous.size)
      assignable = rotation_candidates.map(&:id)
      next_id = in_turn.find { |uid| assignable.include?(uid) } || in_turn.first
    end
    self.rotation_index = rotation_ids.index(next_id) || 0
  end

  def copy_attachment_error(attachment, issue)
    return l(:error_attachment_not_found, name: attachment.filename) unless attachment.readable?

    copy = attachment.copy(container: issue)
    copy.errors.full_messages.join(', ') unless copy.save
  rescue StandardError => e
    Rails.logger.error "Periodictask ##{id}: copying attachment ##{attachment.id} failed: #{e.message}"
    e.message
  end

  # Walks working days (Redmine's non-working days setting) from the anchor's
  # date and keeps the anchor's time of day.
  def next_business_day_occurrence(anchor, now)
    working_days = self.class.working_days
    date = anchor.to_date
    val = anchor
    while val <= now
      date = working_days.add_working_days(date, interval_number)
      val = at_anchor_time(date, anchor)
    end
    val
  end

  # Walks the eligible weeks (every interval_number weeks from the anchor's
  # week) and returns the first selected weekday, at the anchor's time of day,
  # that is due after +now+.
  def next_weekday_occurrence(anchor, now)
    week_start = anchor.beginning_of_week(self.class.week_start_day)
    offsets = weekdays.map { |wday| (wday - week_start.wday) % 7 }.sort
    each_eligible_period(anchor, now, 1.week) do |step|
      base = week_start + (step * interval_number).weeks
      candidates = offsets.map { |offset| at_anchor_time(base + offset.days, anchor) }
      candidates.find { |candidate| due?(candidate, now) }
    end
  end

  # Walks the eligible months (every interval_number months from the anchor's
  # month) and returns the earliest selected ordinal weekday, at the anchor's
  # time of day, that is due after +now+.
  def next_monthly_weekday_occurrence(anchor, now)
    each_eligible_period(anchor, now, 1.month) do |step|
      month = anchor.advance(months: step * interval_number).to_date.beginning_of_month
      candidates = month_weeks.product(weekdays).map { |ordinal, wday| nth_weekday_of_month(month, ordinal, wday) }
      candidates.uniq.sort.map { |date| at_anchor_time(date, anchor) }.find { |candidate| due?(candidate, now) }
    end
  end

  # Yields increasing period steps until the block returns an occurrence,
  # starting close to +now+ so long downtimes do not iterate over every period.
  def each_eligible_period(anchor, now, period)
    step = [((now - anchor) / (interval_number * period.to_i)).floor - 1, 0].max
    loop do
      occurrence = yield(step)
      return occurrence if occurrence

      step += 1
    end
  end

  # Date of the +ordinal+-th +wday+ in the month of +month+ (a first-of-month
  # Date); a missing fifth occurrence yields the last one.
  def nth_weekday_of_month(month, ordinal, wday)
    date = month + ((wday - month.wday) % 7) + ((ordinal - 1) * 7)
    date -= 7 while date.month != month.month
    date
  end

  def at_anchor_time(date, anchor)
    anchor.change(year: date.year, month: date.month, day: date.day)
  end

  # A stored next_run_date has already run, so the next one must be strictly
  # later than now; a blank one may resolve to now itself.
  def due?(candidate, now)
    next_run_date ? candidate > now : candidate >= now
  end

  def validate_recurrence
    return unless monthly_weekday_mode?

    errors.add(:base, l(:error_recurrence_month_weeks_blank)) if month_weeks.empty?
    errors.add(:base, l(:error_recurrence_weekdays_blank)) if weekdays.empty?
  end

  # An end date before the next run would never let the task run again; a
  # next run exactly on the end date is the last one. Checked only when one
  # of the two dates is being set: an ended task has its next run past the end
  # date by construction (the scheduler stores it after the last run, see
  # save_run!) and must stay editable.
  def validate_end_condition
    return unless (end_date_changed? || next_run_date_changed?) &&
                  end_date.present? && next_run_date.present? && end_date < next_run_date

    errors.add(:base, l(:error_end_date_before_next_run))
  end

  # Hidden recurrence inputs are still posted by the form; only keep the ones
  # that apply to the selected unit and monthly mode.
  def clear_irrelevant_recurrence_options
    self.monthly_mode = nil unless interval_units == 'month'
    self.month_weeks = [] unless monthly_weekday_mode?
    self.weekdays = [] unless interval_units == 'week' || monthly_weekday_mode?
  end

  def remap_subtask_attachments
    copies = @attachment_copies
    @attachment_copies = nil
    rows = subtasks.map do |row|
      next row unless row['attachment_ids']

      row.merge('attachment_ids' => row['attachment_ids'].filter_map { |id| copies[id]&.id })
    end
    update_column(:subtasks, rows) unless rows == subtasks
  end

  def validate_subtasks_and_relations
    subtasks.each do |row|
      errors.add(:base, l(:error_subtask_subject_blank)) if row['subject'].blank?
      missing_subtask_custom_fields(row).each do |field|
        errors.add(:base, "#{l(:label_subtask)} \"#{row['subject']}\": " \
                          "#{field.name} #{l('activerecord.errors.messages.blank')}")
      end
    end
    relations.each do |row|
      errors.add(:base, l(:error_relation_type_invalid)) unless IssueRelation::TYPES.key?(row['relation_type'].to_s)
      next if self.class.previous_issue_relation?(row)

      errors.add(:base, l(:error_relation_issue_invalid)) unless row['issue_id'].to_s =~ /\A\d+\z/
    end
  end

  # Required custom fields of the subtask's tracker that it leaves blank, so
  # the form refuses it instead of every run failing to create it. Like
  # Issue#validate_custom_field_values, only fields the author can edit count.
  def missing_subtask_custom_fields(row)
    tracker = Tracker.find_by(id: row['tracker_id'].presence || tracker_id)
    return [] unless project && tracker

    author = User.find_by(id: author_id) || User.current
    issue = Issue.new(project: project, tracker: tracker, author: author,
                      status: IssueStatus.find_by(id: row['status_id']) || tracker.default_status)
    values = row['custom_field_values'] || {}
    issue.editable_custom_field_values(author).map(&:custom_field).select do |field|
      field.is_required? && Array(values.fetch(field.id.to_s, field.default_value)).all?(&:blank?)
    end
  end

  # +current+ is the issue of the run in progress, when it has already been
  # recorded, so **PREVIOUS_ISSUE** in a subtask still means the previous run.
  def parse_macro(str, now, current = nil)
    if str.respond_to?(:gsub!) && str.present?
      str.gsub!(PREVIOUS_ISSUE_MACRO) do
        issue = previous_generated_issue((Regexp.last_match(1) || 1).to_i, current)
        issue ? "##{issue.id}" : ''
      end
      str.gsub!(SHIFTED_MACRO) do
        shift, component = SHIFTED_MACROS.fetch(Regexp.last_match(1))
        date_macro_value(component, now + shift)
      end
      str.gsub!(DATE_MACRO) do
        date_macro_value(Regexp.last_match(1), now + Regexp.last_match(2).to_i.days)
      end
    end
    str
  end

  def date_macro_value(name, time)
    case name
    when 'DAY' then time.strftime('%d')
    when 'WEEKISO' then time.strftime('%V')
    when 'WEEKISO_YEAR' then time.strftime('%G')
    when 'WEEK' then time.strftime('%W')
    when 'QUARTER' then (((time.month - 1) / 3) + 1).to_s
    when 'MONTHNAME' then I18n.localize(time, format: '%B')
    when 'MONTH' then time.strftime('%m')
    when 'YEAR' then time.strftime('%Y')
    end
  end

  def fill_checklists(issue)
    return unless checklists_template_id && self.class.checklists_plugin_installed?

    template = ChecklistTemplate.find_by(id: checklists_template_id)
    return unless template

    issue.checklists_attributes = template.template_items.split("\n").each_with_index.map do |subject, position|
      { is_done: false, subject: subject, position: position }
    end
  end

  # The tagging plugin persists tags from an after_save callback on Issue, so
  # assigning the list before the issue is saved is all that is needed.
  def fill_tags(issue)
    return unless self.class.tags_plugin_installed?

    names = tag_names
    issue.tag_list = names if names.any?
  end

  def fill_custom_fields(issue)
    values = if custom_field_values.respond_to?(:to_unsafe_hash)
               custom_field_values.to_unsafe_hash
             elsif custom_field_values.respond_to?(:to_hash)
               custom_field_values.to_hash
             end

    return if values.nil?

    issue.custom_field_values = values.stringify_keys
  end
end
