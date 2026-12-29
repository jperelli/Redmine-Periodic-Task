require "#{File.dirname(__FILE__)}/../test_helper"

class PeriodictasksTest < ActiveSupport::TestCase
  fixtures :projects, :users, :trackers, :projects_trackers, :issue_statuses,
           :enumerations, :enabled_modules, :roles, :members, :member_roles,
           :versions, :issue_categories, :issues, :attachments

  # Runs before_lock right before the row lock the checker takes on a task,
  # standing in for another trigger that gets to the task first.
  cattr_accessor :before_lock
  Periodictask.prepend(Module.new do
    def with_lock(*args, &)
      PeriodictasksTest.before_lock&.call(self)
      super
    end
  end)

  def setup
    @project = Project.find(1)
    EnabledModule.create!(project: @project, name: 'periodictask')
  end

  def teardown
    self.class.before_lock = nil
  end

  def test_create_valid_periodictask
    task = Periodictask.new(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Valid task',
      interval_number: 1,
      interval_units: 'month'
    )
    assert task.valid?
    assert task.save
  end

  def test_interval_number_required
    task = Periodictask.new(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Task',
      interval_units: 'month'
    )
    task.interval_number = nil # override after_initialize default
    assert_not task.valid?
    assert task.errors[:interval_number].any?
  end

  def test_interval_number_must_be_positive
    task = Periodictask.new(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Task',
      interval_number: -1,
      interval_units: 'month'
    )
    assert_not task.valid?
  end

  def test_interval_number_must_be_integer
    task = Periodictask.new(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Task',
      interval_number: 1.5,
      interval_units: 'month'
    )
    assert_not task.valid?
  end

  def test_interval_units_required
    task = Periodictask.new(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Task',
      interval_number: 1
    )
    task.interval_units = nil # override after_initialize default
    assert_not task.valid?
    assert task.errors[:interval_units].any?
  end

  def test_generate_issue
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Generate issue test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.month.from_now
    )
    issue = task.generate_issue
    assert_not_nil issue
    assert_equal 'Generate issue test', issue.subject
    assert_equal @project.id, issue.project_id
    assert_equal 1, issue.tracker_id
    assert_equal 2, issue.assigned_to_id
    assert_equal task.tracker.default_status_id, issue.status_id
  end

  def test_assigned_to_is_optional
    task = Periodictask.new(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: nil,
      subject: 'Unassigned task',
      interval_number: 1,
      interval_units: 'month'
    )
    assert task.save
    assert_nil task.reload.assigned_to
  end

  def test_generate_issue_without_assignee_leaves_issue_unassigned
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Unassigned issue test',
      interval_number: 1,
      interval_units: 'month'
    )
    @project.update!(default_assigned_to_id: nil)

    issue = task.generate_issue
    assert issue.save
    assert_nil issue.reload.assigned_to_id
  end

  def test_generate_issue_without_assignee_applies_category_default_assignee
    category = IssueCategory.create!(project: @project, name: 'Ops', assigned_to_id: 3)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      issue_category_id: category.id,
      subject: 'Category default assignee test',
      interval_number: 1,
      interval_units: 'month'
    )

    issue = task.generate_issue
    assert issue.save
    assert_equal 3, issue.reload.assigned_to_id
  end

  def test_generate_issue_without_assignee_applies_project_default_assignee
    @project.update!(default_assigned_to_id: 3)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Project default assignee test',
      interval_number: 1,
      interval_units: 'month'
    )

    issue = task.generate_issue
    assert issue.save
    assert_equal 3, issue.reload.assigned_to_id
  end

  def test_generate_issue_configured_assignee_overrides_category_default
    category = IssueCategory.create!(project: @project, name: 'Ops', assigned_to_id: 3)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      issue_category_id: category.id,
      subject: 'Explicit assignee test',
      interval_number: 1,
      interval_units: 'month'
    )

    issue = task.generate_issue
    assert issue.save
    assert_equal 2, issue.reload.assigned_to_id
  end

  def test_generate_issue_with_configured_status
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Completed monthly task',
      status_id: 5,
      interval_number: 1,
      interval_units: 'month'
    )

    assert_equal 5, task.generate_issue.status_id
  end

  def test_generate_issue_with_configured_done_ratio
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Half done task',
      done_ratio: 50,
      interval_number: 1,
      interval_units: 'month'
    )

    with_settings issue_done_ratio: 'issue_field' do
      assert_equal 50, task.generate_issue.done_ratio
    end
  end

  def test_generate_issue_ignores_done_ratio_when_computed_from_status
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Status driven task',
      done_ratio: 50,
      interval_number: 1,
      interval_units: 'month'
    )

    with_settings issue_done_ratio: 'issue_status' do
      assert_equal 0, task.generate_issue.done_ratio
    end
  end

  def test_generate_issue_ignores_done_ratio_when_tracker_disables_it
    tracker = Tracker.find(1)
    tracker.core_fields = tracker.core_fields - ['done_ratio']
    tracker.save!
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Tracker without progress',
      done_ratio: 50,
      interval_number: 1,
      interval_units: 'month'
    )

    with_settings issue_done_ratio: 'issue_field' do
      assert_not task.done_ratio_enabled?
      assert_equal 0, task.generate_issue.done_ratio
    end
  end

  def test_done_ratio_must_be_between_0_and_100
    task = Periodictask.new(project: @project, subject: 'x', interval_number: 1, interval_units: 'month')
    task.done_ratio = 150
    assert_not task.valid?
    task.done_ratio = nil
    assert task.valid?
  end

  def test_generate_issue_with_start_date
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Start date test',
      interval_number: 1,
      interval_units: 'month',
      set_start_date: true,
      next_run_date: 1.month.from_now
    )
    issue = task.generate_issue
    assert_not_nil issue.start_date
  end

  def test_generate_issue_with_due_date
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Due date test',
      interval_number: 1,
      interval_units: 'month',
      due_date_number: 7,
      due_date_units: 'day',
      next_run_date: 1.month.from_now
    )
    issue = task.generate_issue
    assert_not_nil issue.due_date
  end

  def test_estimated_hours_accepts_hmm_format
    task = Periodictask.new
    task.estimated_hours = '1:30'
    assert_equal 1.5, task.estimated_hours
  end

  def test_estimated_hours_accepts_decimal_string
    task = Periodictask.new
    task.estimated_hours = '2.5'
    assert_in_delta 2.5, task.estimated_hours, 0.0001
  end

  def test_estimated_hours_accepts_numeric
    task = Periodictask.new
    task.estimated_hours = 3
    assert_equal 3, task.estimated_hours
  end

  def test_generate_issue_due_date_relative_to_start_date
    now = Time.utc(2026, 3, 10, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Due from start date',
      interval_number: 1,
      interval_units: 'month',
      set_start_date: true,
      due_date_number: 7,
      due_date_units: 'day',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal issue.start_date, now.to_date
    assert_equal issue.start_date + 7.days, issue.due_date.to_date
  end

  def test_generate_issue_due_date_from_now_without_start_date
    now = Time.utc(2026, 3, 10, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Due from now',
      interval_number: 1,
      interval_units: 'month',
      set_start_date: false,
      due_date_number: 7,
      due_date_units: 'day',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal (now + 7.days).to_date, issue.due_date.to_date
  end

  def test_generate_issue_uses_user_timezone_for_start_date_due_date_and_macros
    user = User.find(2)
    user.pref.update!(time_zone: 'Atlantic Time (Canada)') # UTC-4 in winter
    now = Time.utc(2026, 12, 30, 1, 0, 0) # 2026-12-29 21:00 AST

    previous_user = User.current
    User.current = user
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: user.id,
      subject: 'Report **YEAR**-**MONTH**-**DAY**',
      interval_number: 1,
      interval_units: 'day',
      set_start_date: true,
      due_date_number: 3,
      due_date_units: 'day',
      subtasks: [{ 'subject' => 'Sub **DAY**', 'set_start_date' => '1',
                   'due_date_number' => '2', 'due_date_units' => 'day' }],
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal Date.new(2026, 12, 29), issue.start_date
    assert_equal Date.new(2027, 1, 1), issue.due_date
    assert_equal 'Report 2026-12-29', issue.subject

    issue.save!
    assert_empty task.create_subtasks(issue, now)
    child = issue.children.first
    assert_equal Date.new(2026, 12, 29), child.start_date
    assert_equal Date.new(2026, 12, 31), child.due_date
    assert_equal 'Sub 29', child.subject

    no_start = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: user.id,
      subject: 'Due only',
      interval_number: 1,
      interval_units: 'day',
      set_start_date: false,
      due_date_number: 3,
      due_date_units: 'day',
      next_run_date: now
    )
    assert_equal Date.new(2027, 1, 1), no_start.generate_issue(now).due_date
  ensure
    User.current = previous_user
  end

  def test_checker_uses_task_author_timezone_for_start_date
    author = User.find(2)
    author.pref.update!(time_zone: 'Atlantic Time (Canada)')
    now = Time.utc(2026, 12, 30, 1, 0, 0) # 2026-12-29 21:00 AST

    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: author.id,
      subject: 'Evening task',
      interval_number: 1,
      interval_units: 'day',
      set_start_date: true,
      next_run_date: now - 1.minute
    )

    previous_user = User.current
    User.current = User.anonymous
    travel_to(now) { ScheduledTasksChecker.checktasks! }
    assert_equal Date.new(2026, 12, 29), task.last_generated_issue.start_date
  ensure
    User.current = previous_user
  end

  def test_generate_issue_falls_back_to_local_timezone_without_user_time_zone
    previous_tz = ENV.fetch('TZ', nil)
    previous_user = User.current
    ENV['TZ'] = 'America/Halifax'
    User.current = User.anonymous
    now = Time.utc(2026, 12, 30, 1, 0, 0).in_time_zone('UTC') # 2026-12-29 21:00 AST

    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Server tz task',
      interval_number: 1,
      interval_units: 'day',
      set_start_date: true,
      next_run_date: now
    )
    assert_equal Date.new(2026, 12, 29), task.generate_issue(now).start_date
  ensure
    ENV['TZ'] = previous_tz
    User.current = previous_user
  end

  def test_generate_issue_due_date_and_macros_do_not_shift_across_dst_spring_forward
    user = User.find(2)
    user.pref.update!(time_zone: 'Greenland') # springs forward 2026-03-28 23:00 -> 2026-03-29 00:00
    now = ActiveSupport::TimeZone['Greenland'].local(2026, 3, 27, 23, 30, 0).utc

    previous_user = User.current
    User.current = user
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: user.id,
      subject: 'Next day **DAY+1**',
      interval_number: 1,
      interval_units: 'day',
      set_start_date: false,
      due_date_number: 1,
      due_date_units: 'day',
      subtasks: [{ 'subject' => 'Sub **DAY+1**' }],
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal Date.new(2026, 3, 28), issue.due_date
    assert_equal 'Next day 28', issue.subject

    issue.save!
    assert_empty task.create_subtasks(issue, now)
    assert_equal 'Sub 28', issue.children.first.subject
  ensure
    User.current = previous_user
  end

  def test_macro_substitution_in_subject
    now = Time.utc(2026, 3, 15, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Monthly report **MONTH**/**YEAR**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Monthly report 03/2026', issue.subject
  end

  def test_macro_substitution_day_and_week
    now = Time.utc(2026, 6, 15, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Report **DAY** week **WEEK**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal "Report #{now.strftime('%d')} week #{now.strftime('%W')}", issue.subject
  end

  def test_get_next_run_date_monthly
    scheduled = Time.utc(2026, 1, 1, 10, 0, 0)
    now = scheduled + 1.hour # simulate running after scheduled time
    task = Periodictask.new(
      interval_number: 1,
      interval_units: 'month',
      next_run_date: scheduled
    )
    next_date = task.get_next_run_date(now)
    assert next_date > now
    assert_equal 2, next_date.month
  end

  def test_get_next_run_date_weekly
    scheduled = Time.utc(2026, 1, 1, 10, 0, 0)
    now = scheduled + 1.hour
    task = Periodictask.new(
      interval_number: 1,
      interval_units: 'week',
      next_run_date: scheduled
    )
    next_date = task.get_next_run_date(now)
    assert next_date > now
    assert_equal scheduled + 1.week, next_date
  end

  def test_get_next_run_date_daily
    scheduled = Time.utc(2026, 1, 1, 10, 0, 0)
    now = scheduled + 1.hour
    task = Periodictask.new(
      interval_number: 1,
      interval_units: 'day',
      next_run_date: scheduled
    )
    next_date = task.get_next_run_date(now)
    assert next_date > now
    assert_equal scheduled + 1.day, next_date
  end

  def test_get_next_run_date_business_day_keeps_time_of_day
    scheduled = Time.utc(2026, 4, 6, 20, 30, 0) # Monday, outside business hours
    task = Periodictask.new(
      interval_number: 1,
      interval_units: 'business_day',
      next_run_date: scheduled
    )
    assert_equal Time.utc(2026, 4, 7, 20, 30, 0), task.get_next_run_date(scheduled + 5.minutes)
  end

  def test_get_next_run_date_business_day_skips_weekend
    scheduled = Time.utc(2026, 4, 10, 20, 30, 0) # Friday
    task = Periodictask.new(
      interval_number: 1,
      interval_units: 'business_day',
      next_run_date: scheduled
    )
    assert_equal Time.utc(2026, 4, 13, 20, 30, 0), task.get_next_run_date(scheduled + 5.minutes)
  end

  def test_get_next_run_date_yearly
    scheduled = Time.utc(2026, 1, 1, 10, 0, 0)
    now = scheduled + 1.hour
    task = Periodictask.new(
      interval_number: 1,
      interval_units: 'year',
      next_run_date: scheduled
    )
    next_date = task.get_next_run_date(now)
    assert next_date > now
    assert_equal 2027, next_date.year
  end

  def test_belongs_to_project
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Association test',
      interval_number: 1,
      interval_units: 'month'
    )
    assert_equal @project, task.project
    assert_equal @project.id, task.project_id
  end

  def test_default_values_on_new_record
    task = Periodictask.new
    assert_equal 1, task.interval_number
    assert_not_nil task.interval_units
  end

  def test_scheduled_tasks_checker
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Checker test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago
    )

    assert_difference('Issue.count') do
      ScheduledTasksChecker.checktasks!
    end

    task.reload
    assert task.next_run_date > Time.current
    assert_nil task.last_error
  end

  def test_scheduled_tasks_checker_creates_issue_for_task_without_assignee
    category = IssueCategory.create!(project: @project, name: 'Ops', assigned_to_id: 3)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      issue_category_id: category.id,
      subject: 'Unassigned checker test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago
    )

    assert_difference('Issue.count') do
      ScheduledTasksChecker.checktasks!
    end

    issue = Issue.where(subject: 'Unassigned checker test').last
    assert_equal 3, issue.assigned_to_id
    assert_nil task.reload.last_error
  end

  def test_checker_runs_as_task_author_and_restores_current_user
    Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 2,
      subject: 'Current user test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago
    )

    seen = nil
    Periodictask.any_instance.expects(:fill_watchers).with do |_issue|
      seen = User.current.id
      true
    end

    User.current = nil
    ScheduledTasksChecker.checktasks!

    assert_equal 2, seen
    assert User.current.anonymous?
  end

  def test_checker_records_generated_issue_in_history
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'History test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago
    )

    ScheduledTasksChecker.checktasks!

    created = Issue.where(subject: 'History test').last
    assert_includes task.created_issues, created
    assert_equal 1, task.created_issues.count
  end

  def test_checker_copies_attachments_onto_the_generated_issue
    set_fixtures_attachments_directory
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Attachments test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago
    )
    template_attachment = Attachment.find(4).copy(container: task, description: 'Checklist')
    template_attachment.save!

    assert_difference('Attachment.count', 1) do
      ScheduledTasksChecker.checktasks!
    end

    issue = Issue.where(subject: 'Attachments test').to_a.tap { |issues| assert_equal 1, issues.size }.first
    copy = issue.attachments.to_a.tap { |copies| assert_equal 1, copies.size }.first
    assert_not_equal template_attachment.id, copy.id
    assert_equal %w[source.rb Checklist], [copy.filename, copy.description]
    assert_equal template_attachment.author_id, copy.author_id
    assert_equal template_attachment.disk_filename, copy.disk_filename
    assert copy.readable?
    assert_nil task.reload.last_error

    # The copies are independent records: removing the issue's file keeps the
    # template's, and vice versa.
    issue.attachments.delete(copy)
    assert Attachment.exists?(template_attachment.id)
    assert template_attachment.reload.readable?
  end

  def test_checker_keeps_the_issue_and_records_the_error_when_an_attachment_cannot_be_copied
    set_tmp_attachments_directory
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Missing file test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago
    )
    Attachment.find(4).copy(container: task).save! # file not present under the tmp storage path

    assert_difference('Issue.count', 1) do
      assert_no_difference('Attachment.count') do
        ScheduledTasksChecker.checktasks!
      end
    end

    task.reload
    assert_equal 1, task.created_issues.count
    assert_match(/source\.rb/, task.last_error)
    assert_operator task.next_run_date, :>, Time.current
  end

  def test_destroy_deletes_the_attachments
    set_fixtures_attachments_directory
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Destroy test',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.from_now
    )
    attachment = Attachment.find(4).copy(container: task)
    attachment.save!

    assert_difference('Attachment.count', -1) { task.destroy }
    assert_not Attachment.exists?(attachment.id)
    assert Attachment.find(4).readable? # still referenced by issue 2, so the file stays
  end

  def test_record_generated_issue_is_idempotent
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Idempotent history test',
      interval_number: 1,
      interval_units: 'month'
    )
    issue = Issue.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Generated',
      status_id: 1,
      priority_id: IssuePriority.default.id
    )

    task.record_generated_issue(issue)
    task.record_generated_issue(issue)

    assert_equal 1, task.created_issues.count
  end

  def test_generate_issue_with_parent_id
    # Create a parent issue first
    parent_issue = Issue.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Parent issue',
      status_id: 1,
      priority_id: IssuePriority.first.id
    )

    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Child periodic task',
      interval_number: 1,
      interval_units: 'month',
      parent_id: parent_issue.id,
      next_run_date: 1.month.from_now
    )
    issue = task.generate_issue
    assert_not_nil issue
    assert_equal parent_issue.id, issue.parent_id
    assert_equal 'Child periodic task', issue.subject
  end

  def test_generate_issue_without_parent_id
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'No parent task',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.month.from_now
    )
    issue = task.generate_issue
    assert_not_nil issue
    assert_nil issue.parent_id
  end

  def test_periodictask_stores_parent_id
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Store parent test',
      interval_number: 1,
      interval_units: 'month',
      parent_id: 42
    )
    task.reload
    assert_equal 42, task.parent_id
  end

  def test_macro_quarter_q1
    now = Time.utc(2026, 2, 15, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Q**QUARTER** report',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Q1 report', issue.subject
  end

  def test_macro_quarter_q2
    now = Time.utc(2026, 5, 1, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Q**QUARTER**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Q2', issue.subject
  end

  def test_macro_quarter_q3
    now = Time.utc(2026, 9, 30, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Q**QUARTER**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Q3', issue.subject
  end

  def test_macro_quarter_q4
    now = Time.utc(2026, 12, 31, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Q**QUARTER**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Q4', issue.subject
  end

  def test_macro_weekiso
    now = Time.utc(2026, 1, 5, 10, 0, 0) # Monday of ISO week 02
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Week **WEEKISO**',
      interval_number: 1,
      interval_units: 'week',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal "Week #{now.strftime('%V')}", issue.subject
  end

  def test_macro_previous_month_on_march_1st
    now = Time.utc(2026, 3, 1, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Report **PREVIOUS_MONTH**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Report 02', issue.subject
  end

  def test_macro_previous_monthname_on_march_1st
    now = Time.utc(2026, 3, 1, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Report **PREVIOUS_MONTHNAME**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Report February', issue.subject
  end

  def test_macro_previous_month_on_january_1st
    now = Time.utc(2026, 1, 1, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Report **PREVIOUS_MONTH**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal 'Report 12', issue.subject
  end

  def test_macro_substitution_in_description
    now = Time.utc(2026, 7, 20, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Test',
      description: 'Q**QUARTER** W**WEEKISO** **PREVIOUS_MONTH**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )
    issue = task.generate_issue(now)
    assert_equal "Q3 W#{now.strftime('%V')} 06", issue.description
  end

  def test_macro_shifted_month_and_week
    now = Time.utc(2026, 7, 20, 10, 0, 0)
    str = parse_macro(
      'M**MONTH** P**PREVIOUS_MONTH** N**NEXT_MONTH** W**WEEK** NW**NEXT_WEEK** I**WEEKISO** NI**NEXT_WEEKISO**',
      now
    )
    next_week = now + 1.week
    assert_equal "M07 P06 N08 W#{now.strftime('%W')} NW#{next_week.strftime('%W')} " \
                 "I#{now.strftime('%V')} NI#{next_week.strftime('%V')}", str
  end

  def test_macro_next_monthname
    now = Time.utc(2026, 12, 20, 10, 0, 0)
    assert_equal 'January', parse_macro('**NEXT_MONTHNAME**', now)
  end

  # **YEAR** is the year of the run, so a shifted month needs its own year macro
  # to stay consistent across a year boundary.
  def test_macro_shifted_month_year_across_year_boundary
    assert_equal '12/2025',
                 parse_macro('**PREVIOUS_MONTH**/**PREVIOUS_MONTH_YEAR**', Time.utc(2026, 1, 15, 10, 0, 0))
    assert_equal '01/2027',
                 parse_macro('**NEXT_MONTH**/**NEXT_MONTH_YEAR**', Time.utc(2026, 12, 15, 10, 0, 0))
  end

  # An ISO week number belongs to the ISO week-based year, which drifts from the
  # calendar year around New Year in both directions.
  def test_macro_weekiso_year_follows_iso_year
    assert_equal '01/2026',
                 parse_macro('**WEEKISO**/**WEEKISO_YEAR**', Time.utc(2025, 12, 29, 10, 0, 0))
    assert_equal '53/2026',
                 parse_macro('**WEEKISO**/**WEEKISO_YEAR**', Time.utc(2027, 1, 1, 10, 0, 0))
    assert_equal '53/2026',
                 parse_macro('**NEXT_WEEKISO**/**NEXT_WEEKISO_YEAR**', Time.utc(2026, 12, 25, 10, 0, 0))
    # %W numbers weeks from the first Monday, so 2027-01-01 (a Friday) is week 00
    assert_equal '00/2027',
                 parse_macro('**NEXT_WEEK**/**NEXT_WEEK_YEAR**', Time.utc(2026, 12, 25, 10, 0, 0))
  end

  def parse_macro(str, now)
    Periodictask.new.send(:parse_macro, str.dup, now)
  end

  def test_macro_day_offsets_shift_the_whole_date
    now = Time.utc(2027, 1, 1, 10, 0, 0)

    assert_equal '31/12/2026', parse_macro('**DAY-1**/**MONTH-1**/**YEAR-1**', now)
    assert_equal '02/01/2027', parse_macro('**DAY+1**/**MONTH+1**/**YEAR+1**', now)
    assert_equal '01/01/2027', parse_macro('**DAY**/**MONTH**/**YEAR**', now)
  end

  def test_macro_day_offsets_apply_to_every_date_macro
    now = Time.utc(2026, 9, 30, 10, 0, 0) # Wednesday of ISO week 40

    assert_equal 'October 4 41 40', parse_macro('**MONTHNAME+1** **QUARTER+1** **WEEKISO+7** **WEEK+7**', now)
    assert_equal 'September 3 40 39', parse_macro('**MONTHNAME-1** **QUARTER-1** **WEEKISO-1** **WEEK-1**', now)
  end

  def test_macro_day_offsets_ignore_unsupported_forms
    now = Time.utc(2026, 9, 30, 10, 0, 0)

    assert_equal '**DAY+one**', parse_macro('**DAY+one**', now)
    assert_equal '**DAY+10000**', parse_macro('**DAY+10000**', now)
    assert_equal '**PREVIOUS_MONTH-1**', parse_macro('**PREVIOUS_MONTH-1**', now)
  end

  def test_macro_day_offset_in_generated_issue
    now = Time.utc(2026, 3, 1, 10, 0, 0)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Report **DAY-1**/**MONTH-1**',
      description: 'Due **DAY+6**/**MONTH+6**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: now
    )

    issue = task.generate_issue(now)
    assert_equal 'Report 28/02', issue.subject
    assert_equal 'Due 07/03', issue.description
  end

  def test_fill_custom_fields_assigns_hash_loaded_from_db
    task = Periodictask.new(custom_field_values: { 10 => 'Stored value' })
    issue = Struct.new(:custom_field_values).new

    task.send(:fill_custom_fields, issue)

    assert_equal({ '10' => 'Stored value' }, issue.custom_field_values)
  end

  def test_fill_custom_fields_assigns_action_controller_parameters
    task = Periodictask.new(custom_field_values: ActionController::Parameters.new('10' => 'Param value'))
    issue = Struct.new(:custom_field_values).new

    task.send(:fill_custom_fields, issue)

    assert_equal({ '10' => 'Param value' }, issue.custom_field_values)
  end

  # --- Priority tests ---

  def test_generate_issue_without_priority_uses_default
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'No priority set',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.month.from_now
    )
    assert_nil task.priority_id
    issue = task.generate_issue
    assert_not_nil issue
    # When priority_id is nil, the issue should use Redmine's default priority
    assert_not_nil issue.priority
  end

  def test_generate_issue_with_priority
    priority = IssuePriority.find_by(name: 'High') || IssuePriority.active.last
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'With priority',
      interval_number: 1,
      interval_units: 'month',
      priority_id: priority.id,
      next_run_date: 1.month.from_now
    )
    issue = task.generate_issue
    assert_not_nil issue
    assert_equal priority.id, issue.priority_id
  end

  def test_periodictask_stores_priority_id
    priority = IssuePriority.active.first
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Store priority test',
      interval_number: 1,
      interval_units: 'month',
      priority_id: priority.id
    )
    task.reload
    assert_equal priority.id, task.priority_id
  end

  def test_priority_id_defaults_to_nil
    task = Periodictask.new
    assert_nil task.priority_id
  end

  # --- Watcher tests ---

  def test_watcher_user_ids_defaults_to_empty
    task = Periodictask.new
    assert_equal [], task.watcher_user_ids
  end

  def test_watcher_user_ids_handles_persisted_nil
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Nil watchers test',
      interval_number: 1,
      interval_units: 'month',
      watcher_user_ids: [1]
    )
    task.update_column(:watcher_user_ids, nil)
    task.reload

    assert_equal [], task.watcher_user_ids
  end

  def test_periodictask_stores_watcher_user_ids
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Store watchers test',
      interval_number: 1,
      interval_units: 'month',
      watcher_user_ids: [1, 2]
    )
    task.reload
    assert_equal [1, 2], task.watcher_user_ids
  end

  def test_periodictask_stores_empty_watcher_user_ids
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Empty watchers test',
      interval_number: 1,
      interval_units: 'month',
      watcher_user_ids: []
    )
    task.reload
    assert_equal [], task.watcher_user_ids
  end

  def test_fill_watchers_adds_watchers_to_persisted_issue
    user = User.find(2)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Watcher fill test',
      interval_number: 1,
      interval_units: 'month',
      watcher_user_ids: [user.id],
      next_run_date: 1.day.ago
    )
    issue = task.generate_issue
    issue.priority_id ||= IssuePriority.default.id
    issue.status_id ||= IssueStatus.default.id
    issue.save!

    task.fill_watchers(issue)
    assert issue.watched_by?(user)
  end

  def test_fill_watchers_skips_invalid_user_ids
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Invalid watcher test',
      interval_number: 1,
      interval_units: 'month',
      watcher_user_ids: [999_999],
      next_run_date: 1.day.ago
    )
    issue = task.generate_issue
    issue.priority_id ||= IssuePriority.default.id
    issue.status_id ||= IssueStatus.default.id
    issue.save!

    # Should not raise
    assert_nothing_raised do
      task.fill_watchers(issue)
    end
  end

  def test_scheduled_checker_with_priority_and_watchers
    user = User.find(2)
    priority = IssuePriority.active.last
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Checker priority+watchers test',
      interval_number: 1,
      interval_units: 'month',
      priority_id: priority.id,
      watcher_user_ids: [user.id],
      next_run_date: 1.day.ago
    )

    assert_difference('Issue.count') do
      ScheduledTasksChecker.checktasks!
    end

    created_issue = Issue.where(subject: 'Checker priority+watchers test').last
    assert_not_nil created_issue
    assert_equal priority.id, created_issue.priority_id
    assert created_issue.watched_by?(user)

    task.reload
    assert task.next_run_date > Time.current
    assert_nil task.last_error
  end

  def test_tag_list_is_normalized_from_string_or_array
    task = Periodictask.new(tag_list: ' ops, weekly ,,ops ')
    assert_equal 'ops, weekly', task.tag_list
    assert_equal %w[ops weekly], task.tag_names

    task.tag_list = ['a', ' b ', '', nil]
    assert_equal 'a, b', task.tag_list

    task.tag_list = ''
    assert_nil task.tag_list
    assert_equal [], task.tag_names
  end

  def test_generate_issue_ignores_tags_without_tagging_plugin
    skip 'a tagging plugin is installed' if Periodictask.tags_plugin_installed?

    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Tagged', tag_list: 'ops')
    issue = task.generate_issue
    assert_not issue.respond_to?(:tag_list)
  end

  def test_generate_issue_assigns_tags_when_tagging_plugin_present
    skip 'a tagging plugin is installed' if Periodictask.tags_plugin_installed?

    with_fake_tagging_plugin do
      task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Tagged')
      task.tag_list = 'ops, weekly'
      assert_equal %w[ops weekly], task.generate_issue.tag_list

      untagged = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Untagged')
      assert_nil untagged.generate_issue.tag_list
    end
  end

  # --- Checklists ---

  def test_generate_issue_ignores_checklists_without_checklists_plugin
    skip 'the checklists plugin is installed' if Periodictask.checklists_plugin_installed?

    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Checklist',
                            checklists_template_id: 1)
    assert_not task.generate_issue.respond_to?(:checklists_attributes)
  end

  def test_generate_issue_fills_checklists_when_plugin_present
    with_fake_checklists_plugin("First\nSecond") do
      task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Checklist',
                              checklists_template_id: 1)

      assert_equal [{ is_done: false, subject: 'First', position: 0 },
                    { is_done: false, subject: 'Second', position: 1 }],
                   task.generate_issue.checklists_attributes
    end
  end

  def test_generate_issue_ignores_a_deleted_checklist_template
    with_fake_checklists_plugin("First\nSecond") do
      task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Checklist',
                              checklists_template_id: 404)

      assert_nil task.generate_issue.checklists_attributes
    end
  end

  # --- Subtasks and relations ---

  def test_subtasks_accepts_indexed_hash_and_drops_blank_rows
    filled = { 'subject' => ' Prepare ', 'tracker_id' => '2', 'assigned_to_id' => '', 'estimated_hours' => '1:30' }
    blank = { 'subject' => '', 'tracker_id' => '', 'assigned_to_id' => '', 'estimated_hours' => '',
              'custom_field_values' => { '1' => '' } }
    task = Periodictask.new(subtasks: { '0' => filled, '1' => blank })

    expected = { 'subject' => 'Prepare', 'tracker_id' => '2', 'estimated_hours' => 1.5 }
    assert_equal [expected], task.subtasks
  end

  def test_subtasks_casts_issue_fields_and_keeps_only_what_is_set
    row = { 'subject' => 'Prepare', 'is_private' => '1', 'set_start_date' => '0', 'due_date_number' => '',
            'due_date_units' => 'week', 'watcher_user_ids' => ['', '3', '3'], 'attachment_ids' => [''],
            'tag_list' => 'b, a,, b',
            'custom_fields' => [{ 'id' => 1, 'value' => ' MySQL ' }, { 'id' => 2, 'value' => '' }] }
    task = Periodictask.new(subtasks: [row])

    expected = { 'subject' => 'Prepare', 'is_private' => true, 'watcher_user_ids' => [3], 'tag_list' => 'b, a',
                 'custom_field_values' => { '1' => 'MySQL', '2' => '' } }
    assert_equal [expected], task.subtasks
  end

  def test_subtask_without_its_required_custom_field_is_invalid
    field = IssueCustomField.create!(name: 'Account', field_format: 'string', is_required: true, is_for_all: true,
                                     trackers: [Tracker.find(2)])
    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Parent',
                            interval_number: 1, interval_units: 'month', next_run_date: 1.day.from_now,
                            subtasks: [{ 'subject' => 'Child', 'tracker_id' => '2' },
                                       { 'subject' => 'Other tracker', 'tracker_id' => '1' }])
    assert_not task.valid?
    assert_includes task.errors.full_messages.join, '"Child": Account'
    assert_not_includes task.errors.full_messages.join, 'Other tracker'

    task.subtasks = [{ 'subject' => 'Child', 'tracker_id' => '2',
                       'custom_field_values' => { field.id.to_s => 'Cash' } }]
    assert task.valid?, task.errors.full_messages.inspect
  end

  def test_subtask_may_leave_blank_a_required_custom_field_its_author_cannot_edit
    IssueCustomField.create!(name: 'Audit', field_format: 'string', is_required: true, is_for_all: true,
                             trackers: [Tracker.find(2)], visible: false, role_ids: [2])
    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 2, subject: 'Parent',
                            interval_number: 1, interval_units: 'month', next_run_date: 1.day.from_now,
                            subtasks: [{ 'subject' => 'Child', 'tracker_id' => '2' }])
    assert task.valid?, task.errors.full_messages.inspect
  end

  def test_copy_from_issue_drops_a_closed_version_of_a_child
    issue = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Parent', status_id: 1)
    child = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Old', parent_issue_id: issue.id,
                          status_id: 1, fixed_version_id: 3)
    child.update_column(:fixed_version_id, Version.find_by!(project: @project, status: 'closed').id)

    task = Periodictask.new(project: @project, author_id: 2).copy_from_issue(issue)
    assert_nil task.subtasks.first['fixed_version_id']
  end

  def test_subtask_issue_fields_are_set_on_the_generated_child
    User.current = User.find(1)
    set_fixtures_attachments_directory
    field = IssueCustomField.create!(name: 'Checklist owner', field_format: 'string', is_required: true,
                                     is_for_all: true, trackers: [Tracker.find(2)])
    task = Periodictask.create!(project: @project, tracker_id: 1, author_id: 1, subject: 'Parent',
                                interval_number: 1, interval_units: 'month', next_run_date: 1.day.ago)
    attachment = Attachment.find(4).copy(container: task)
    attachment.save!
    task.update!(subtasks: [{
                   'subject' => 'Child', 'tracker_id' => '2', 'is_private' => '1', 'status_id' => '2',
                   'priority_id' => '6', 'assigned_to_id' => '3', 'issue_category_id' => '1',
                   'fixed_version_id' => '3', 'set_start_date' => '1', 'due_date_number' => '3',
                   'due_date_units' => 'day', 'estimated_hours' => '1:30', 'watcher_user_ids' => ['2'],
                   'attachment_ids' => [attachment.id.to_s], 'custom_field_values' => { field.id.to_s => 'Ops' }
                 }])

    assert_difference('Issue.count', 2) { ScheduledTasksChecker.checktasks! }

    child = Issue.find_by(subject: 'Child')
    assert_equal [2, true, 2, 6, 3, 1, 3],
                 [child.tracker_id, child.is_private, child.status_id, child.priority_id,
                  child.assigned_to_id, child.category_id, child.fixed_version_id]
    assert_equal [Date.current, Date.current + 3], [child.start_date, child.due_date]
    assert_in_delta 1.5, child.estimated_hours
    assert_equal [2], child.watcher_user_ids
    assert_equal ['source.rb'], child.attachments.map(&:filename)
    assert_equal 'Ops', child.custom_field_value(field)
    assert_nil task.reload.last_error
  ensure
    User.current = nil
  end

  def test_relations_drops_rows_without_issue
    task = Periodictask.new(relations: [{ 'relation_type' => 'relates', 'issue_id' => '', 'delay' => '' },
                                        { 'relation_type' => 'blocks', 'issue_id' => '7', 'delay' => '' }])
    assert_equal [{ 'relation_type' => 'blocks', 'issue_id' => '7', 'delay' => nil }], task.relations
  end

  def test_subtask_without_subject_is_invalid
    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Parent',
                            subtasks: [{ 'tracker_id' => '1', 'subject' => '' }])
    assert_not task.valid?
    assert_includes task.errors.full_messages, I18n.t(:error_subtask_subject_blank)
  end

  def test_relation_with_bad_type_or_issue_is_invalid
    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Parent',
                            relations: [{ 'relation_type' => 'bogus', 'issue_id' => 'abc' }])
    assert_not task.valid?
    assert_includes task.errors.full_messages, I18n.t(:error_relation_type_invalid)
    assert_includes task.errors.full_messages, I18n.t(:error_relation_issue_invalid)
  end

  def test_checker_creates_subtasks_and_relations
    User.current = User.find(1)
    related = Issue.create!(project: @project, tracker_id: 1, author_id: 1, subject: 'Existing',
                            status_id: 1, priority_id: IssuePriority.default.id)
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      assigned_to_id: 2,
      subject: 'Parent **MONTH**',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago,
      subtasks: [
        { 'subject' => 'Step one **YEAR**', 'description' => 'Due **MONTH**', 'tracker_id' => '2',
          'assigned_to_id' => '3', 'estimated_hours' => '2' },
        { 'subject' => 'Step two' }
      ],
      relations: [{ 'relation_type' => 'blocks', 'issue_id' => related.id.to_s }]
    )

    assert_difference('Issue.count', 3) do
      ScheduledTasksChecker.checktasks!
    end

    parent = Issue.where(subject: "Parent #{Time.current.strftime('%m')}").last
    children = parent.children.order(:id).to_a
    assert_equal ["Step one #{Time.current.year}", 'Step two'], children.map(&:subject)
    assert_equal [2, 1], children.map(&:tracker_id)
    assert_equal [3, 2], children.map(&:assigned_to_id)
    assert_equal 2.0, children.first.estimated_hours
    assert_equal(["Due #{Time.current.strftime('%m')}", ''], children.map { |c| c.description.to_s })
    assert_equal 3, task.created_issues.count

    relation = parent.relations_from.first
    assert_equal 'blocks', relation.relation_type
    assert_equal related.id, relation.issue_to_id

    task.reload
    assert_nil task.last_error
  ensure
    User.current = nil
  end

  def test_relation_to_missing_issue_is_reported_in_last_error
    task = Periodictask.create!(
      project: @project,
      tracker_id: 1,
      author_id: 1,
      subject: 'Bad relation',
      interval_number: 1,
      interval_units: 'month',
      next_run_date: 1.day.ago,
      relations: [{ 'relation_type' => 'relates', 'issue_id' => '999999' }]
    )

    assert_difference('Issue.count', 1) do
      ScheduledTasksChecker.checktasks!
    end

    task.reload
    assert_match(/#999999/, task.last_error)
    assert task.next_run_date > Time.current
  end

  # --- Previous generated issue ---

  def test_previous_issue_macro_is_blank_on_the_first_run_and_links_later_runs
    task = Periodictask.create!(
      project: @project, tracker_id: 1, author_id: 1,
      subject: 'Weekly report',
      description: 'Previous report: **PREVIOUS_ISSUE**',
      interval_number: 1, interval_units: 'week', next_run_date: 1.day.ago
    )

    ScheduledTasksChecker.checktasks!
    first = task.created_issues.first
    assert_equal 'Previous report: ', first.description

    task.reload.update!(next_run_date: 1.day.ago)
    ScheduledTasksChecker.checktasks!
    second = task.created_issues.first
    assert_not_equal first.id, second.id
    assert_equal "Previous report: ##{first.id}", second.description
  end

  def test_previous_issue_macro_offset_selects_older_runs
    task = Periodictask.create!(
      project: @project, tracker_id: 1, author_id: 1, subject: 'Report',
      interval_number: 1, interval_units: 'week', next_run_date: 1.day.ago
    )
    issues = 3.times.map do |i|
      issue = Issue.create!(project: @project, tracker_id: 1, author_id: 1, subject: "Run #{i}",
                            status_id: 1, priority_id: IssuePriority.default.id)
      task.periodictask_issues.create!(issue_id: issue.id, created_at: (3 - i).days.ago)
      issue
    end

    assert_equal "##{issues[2].id}", task.send(:parse_macro, '**PREVIOUS_ISSUE**'.dup, Time.current)
    assert_equal "##{issues[2].id}", task.send(:parse_macro, '**PREVIOUS_ISSUE-1**'.dup, Time.current)
    assert_equal "##{issues[1].id}", task.send(:parse_macro, '**PREVIOUS_ISSUE-2**'.dup, Time.current)
    assert_equal "##{issues[0].id}", task.send(:parse_macro, '**PREVIOUS_ISSUE-3**'.dup, Time.current)
    assert_equal '', task.send(:parse_macro, '**PREVIOUS_ISSUE-4**'.dup, Time.current)
    assert_equal '**PREVIOUS_ISSUE-0** **PREVIOUS_ISSUE+1**',
                 task.send(:parse_macro, '**PREVIOUS_ISSUE-0** **PREVIOUS_ISSUE+1**'.dup, Time.current)
  end

  def test_previous_issue_macro_is_blank_for_an_unsaved_task
    assert_equal 'Report ', parse_macro('Report **PREVIOUS_ISSUE**', Time.current)
  end

  # The generated issue is recorded before its subtasks are created, so the
  # macro in a subtask subject must still resolve to the run before.
  def test_previous_issue_macro_in_subtasks_skips_the_current_run
    task = Periodictask.create!(
      project: @project, tracker_id: 1, author_id: 1, subject: 'Parent',
      subtasks: [{ 'subject' => 'Compare with **PREVIOUS_ISSUE**' }],
      interval_number: 1, interval_units: 'week', next_run_date: 1.day.ago
    )

    ScheduledTasksChecker.checktasks!
    first_parent = Issue.where(subject: 'Parent').last
    assert_equal ['Compare with '], first_parent.children.map(&:subject)

    task.reload.update!(next_run_date: 1.day.ago)
    ScheduledTasksChecker.checktasks!
    second_parent = Issue.where(subject: 'Parent').order(:id).last
    assert_not_equal first_parent.id, second_parent.id
    assert_equal ["Compare with ##{first_parent.id}"], second_parent.children.map(&:subject)
    assert_equal second_parent, task.previous_generated_issue
  end

  def test_relations_accepts_the_previous_issue_target_from_the_form
    task = Periodictask.new(relations: { '0' => { 'relation_type' => 'follows', 'target' => 'previous_issue',
                                                  'issue_id' => '', 'delay' => '2' },
                                         '1' => { 'relation_type' => 'relates', 'target' => 'issue',
                                                  'issue_id' => '7', 'delay' => '' },
                                         '2' => { 'relation_type' => 'relates', 'target' => 'issue',
                                                  'issue_id' => '', 'delay' => '' } })
    assert_equal [{ 'relation_type' => 'follows', 'issue_id' => 'previous_issue', 'delay' => '2' },
                  { 'relation_type' => 'relates', 'issue_id' => '7', 'delay' => nil }], task.relations
  end

  def test_relation_to_the_previous_issue_is_valid
    task = Periodictask.new(project: @project, tracker_id: 1, author_id: 1, subject: 'Parent',
                            relations: [{ 'relation_type' => 'follows', 'issue_id' => 'previous_issue' }])
    assert task.valid?

    task.relations = [{ 'relation_type' => 'follows', 'issue_id' => 'previous' }]
    assert_not task.valid?
    assert_includes task.errors.full_messages, I18n.t(:error_relation_issue_invalid)
  end

  def test_relation_to_the_previous_issue_links_consecutive_runs
    task = Periodictask.create!(
      project: @project, tracker_id: 1, author_id: 1, subject: 'Chained',
      subtasks: [{ 'subject' => 'Child' }],
      relations: [{ 'relation_type' => 'follows', 'issue_id' => 'previous_issue', 'delay' => '1' }],
      interval_number: 1, interval_units: 'week', next_run_date: 1.day.ago
    )

    assert_no_difference('IssueRelation.count') do
      ScheduledTasksChecker.checktasks!
    end
    first = Issue.where(subject: 'Chained').last
    assert_nil task.reload.last_error

    task.update!(next_run_date: 1.day.ago)
    assert_difference('IssueRelation.count', 1) do
      ScheduledTasksChecker.checktasks!
    end
    second = Issue.where(subject: 'Chained').order(:id).last
    relation = second.relations.first
    # Redmine stores a `follows` as the reverse `precedes` from the other issue.
    assert_equal 'follows', relation.relation_type_for(second)
    assert_equal first, relation.other_issue(second)
    assert_equal 1, relation.delay
    assert_nil task.reload.last_error

    task.update!(next_run_date: 1.day.ago)
    ScheduledTasksChecker.checktasks!
    third = Issue.where(subject: 'Chained').order(:id).last
    assert_equal [second], third.relations.map { |r| r.other_issue(third) }.to_a
  end

  def test_copy_from_takes_the_template_but_not_the_identity
    source = Periodictask.create!(
      project: @project, tracker_id: 1, assigned_to_id: 2, author_id: 2,
      subject: 'Source task', interval_number: 2, interval_units: 'week',
      weekdays: [1, 3], subtasks: [{ 'subject' => 'Child' }], last_error: 'boom'
    )

    copy = Periodictask.new(project: @project, author_id: 3).copy_from(source)

    assert_equal 'Source task', copy.subject
    assert_equal [2, 'week'], [copy.interval_number, copy.interval_units]
    assert_equal [1, 3], copy.weekdays
    assert_equal [{ 'subject' => 'Child' }], copy.subtasks
    assert_nil copy.id
    assert_nil copy.last_error
    assert_equal 3, copy.author_id
    assert copy.save
  end

  def test_copy_from_issue_takes_the_issue_fields_but_not_status_or_schedule
    field = IssueCustomField.create!(name: 'Environment', field_format: 'string', is_for_all: true,
                                     trackers: Tracker.all)
    parent = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Parent',
                           status_id: 1, priority_id: 4)
    issue = Issue.new(
      project: @project, tracker_id: 1, author_id: 2, subject: 'Renew certificate',
      description: 'Run certbot', status_id: 2, priority_id: 5, assigned_to_id: 3,
      category_id: 1, fixed_version_id: 3, parent_issue_id: parent.id,
      estimated_hours: 1.5, done_ratio: 40, due_date: Date.current + 7
    )
    issue.custom_field_values = { field.id.to_s => 'production' }
    issue.save!
    issue.add_watcher(User.find(3))

    task = Periodictask.new(project: @project, author_id: 2).copy_from_issue(issue)

    assert_equal 'Renew certificate', task.subject
    assert_equal 'Run certbot', task.description
    assert_equal [1, 5, 3, 1, 3, parent.id],
                 [task.tracker_id, task.priority_id, task.assigned_to_id,
                  task.issue_category_id, task.fixed_version_id, task.parent_id]
    assert_in_delta 1.5, task.estimated_hours
    assert_equal 40, task.done_ratio
    assert_equal 'production', task.custom_field_values[field.id.to_s]
    assert_equal [3], task.watcher_user_ids
    assert_nil task.status_id
    assert_nil task.next_run_date
    assert_equal [1, 'day'], [task.interval_number, task.interval_units]
    assert_nil task.id
    assert task.save
    assert_equal 'production', task.generate_issue.custom_field_value(field)
  end

  def test_copy_from_issue_takes_its_subtasks_and_relations
    User.current = User.find(1)
    field = IssueCustomField.create!(name: 'Account', field_format: 'string', is_required: true, is_for_all: true,
                                     trackers: [Tracker.find(2)])
    issue = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Monthly close',
                          status_id: 1, priority_id: 4)
    child = Issue.new(project: @project, tracker_id: 2, author_id: 2, subject: 'Reconcile',
                      description: 'Bank and cash', assigned_to_id: 3, estimated_hours: 2,
                      parent_issue_id: issue.id, status_id: 2, priority_id: 6,
                      category_id: 1, fixed_version_id: 3, done_ratio: 30)
    child.custom_field_values = { field.id.to_s => 'Cash' }
    child.save!
    child.add_watcher(User.find(2))
    Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Report', parent_issue_id: issue.id,
                  status_id: 1, priority_id: 4)
    Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Secret', parent_issue_id: issue.id,
                  is_private: true, status_id: 1, priority_id: 4)
    Issue.create!(project_id: 3, tracker_id: 1, author_id: 2, subject: 'Elsewhere', parent_issue_id: issue.id,
                  status_id: 1, priority_id: 4)
    blocker = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Blocker',
                            status_id: 1, priority_id: 4)
    related = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Related',
                            status_id: 1, priority_id: 4)
    original = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Original',
                             status_id: 1, priority_id: 4)
    IssueRelation.create!(issue_from: blocker, issue_to: issue, relation_type: 'blocks')
    IssueRelation.create!(issue_from: issue, issue_to: related, relation_type: 'relates')
    IssueRelation.create!(issue_from: original, issue_to: issue, relation_type: 'copied_to')

    task = Periodictask.new(project: @project, author_id: 2).copy_from_issue(issue)

    assert_equal([
                   { 'tracker_id' => 2, 'subject' => 'Reconcile', 'description' => 'Bank and cash', 'priority_id' => 6,
                     'assigned_to_id' => 3, 'issue_category_id' => 1, 'fixed_version_id' => 3, 'estimated_hours' => 2.0,
                     'done_ratio' => 30, 'watcher_user_ids' => [2] },
                   { 'tracker_id' => 1, 'subject' => 'Report', 'priority_id' => 4 }
                 ], task.subtasks.map { |row| row.except('custom_field_values') })
    assert_equal 'Cash', task.subtasks.first['custom_field_values'][field.id.to_s]
    assert_equal([{ 'relation_type' => 'blocked', 'issue_id' => blocker.id.to_s, 'delay' => nil },
                  { 'relation_type' => 'relates', 'issue_id' => related.id.to_s, 'delay' => nil }],
                 task.relations.sort_by { |r| r['issue_id'].to_i })
    assert task.save
  ensure
    User.current = nil
  end

  def test_copy_from_issue_leaves_a_zero_done_ratio_at_the_default
    issue = Issue.create!(project: @project, tracker_id: 1, author_id: 2, subject: 'Plain',
                          status_id: 1, priority_id: 4)
    task = Periodictask.new(project: @project, author_id: 2).copy_from_issue(issue)
    assert_nil task.done_ratio
  end

  def test_task_is_active_by_default
    task = Periodictask.create!(
      project: @project, tracker_id: 1, assigned_to_id: 2, author_id: 2,
      subject: 'Active by default', interval_number: 1, interval_units: 'month'
    )

    assert task.reload.is_active?
    assert_not task.ended?
    assert task.runnable?
  end

  def test_checker_ignores_disabled_tasks
    Periodictask.create!(
      project: @project, tracker_id: 1, assigned_to_id: 2, author_id: 2,
      subject: 'Disabled task', interval_number: 1, interval_units: 'month',
      next_run_date: 1.day.ago, is_active: false
    )

    assert_no_difference('Issue.count') do
      ScheduledTasksChecker.checktasks!
    end
  end

  def test_generated_issue_gets_the_target_version
    version = Version.find(3)
    task = Periodictask.create!(
      project: @project, tracker_id: 1, assigned_to_id: 2, author_id: 2,
      subject: 'Versioned task', interval_number: 1, interval_units: 'month',
      next_run_date: 1.day.ago, fixed_version_id: version.id
    )

    assert_difference('Issue.count') do
      ScheduledTasksChecker.checktasks!
    end

    assert_equal version, Issue.where(subject: 'Versioned task').last.fixed_version
    assert_nil task.reload.last_error
  end

  def test_rotation_ids_are_normalized_keeping_their_order
    task = Periodictask.new(rotation_ids: ['3', '', '2', 'x', 3, '0', '-1'])

    assert_equal [3, 2], task.rotation_ids
    assert_equal 0, task.rotation_index
    assert task.rotation?
    assert_not Periodictask.new.rotation?
  end

  def test_rotation_candidates_are_the_assignable_users_of_the_project
    task = Periodictask.new(project: @project)
    candidates = task.rotation_candidates

    assert_equal [2, 3], candidates.map(&:id).sort
    assert candidates.all?(User)
  end

  def test_generated_issues_rotate_through_the_users_and_wrap_around
    task = create_rotation_task(rotation_ids: [3, 2])

    assignees = 3.times.map { run_task(task).assigned_to_id }

    assert_equal [3, 2, 3], assignees
    assert_equal 1, task.reload.rotation_index
  end

  def test_rotation_starts_at_the_stored_index
    task = create_rotation_task(rotation_ids: [3, 2], rotation_index: 1)

    assert_equal 2, task.next_rotation_user.id
    assert_equal 2, run_task(task).assigned_to_id
    assert_equal 0, task.rotation_index
  end

  def test_rotation_skips_users_no_longer_assignable_and_logs_it
    # User 5 is a locked member of the project, user 4 is not a member at all.
    task = create_rotation_task(rotation_ids: [5, 4, 3, 2])

    Rails.logger.expects(:warn).with(regexp_matches(/rotation skipped user #5/))
    Rails.logger.expects(:warn).with(regexp_matches(/rotation skipped user #4/))
    assert_equal 3, run_task(task).assigned_to_id
    assert_equal 3, task.rotation_index
  end

  def test_rotation_falls_back_to_the_assignee_when_nobody_is_assignable
    task = create_rotation_task(rotation_ids: [5, 4], rotation_index: 1)

    Rails.logger.expects(:warn).twice
    issue = run_task(task)

    assert_equal 2, issue.assigned_to_id
    assert_equal 1, task.rotation_index
  end

  def test_rotation_index_is_not_advanced_when_the_issue_is_not_saved
    task = create_rotation_task(rotation_ids: [3, 2])
    issue = task.generate_issue

    assert_equal 3, issue.assigned_to_id
    assert_equal 0, task.reload.rotation_index
  end

  def test_checker_rotates_across_runs_and_persists_the_index
    task = create_rotation_task(rotation_ids: [3, 2], next_run_date: 1.day.ago)

    assignees = 3.times.map do
      ScheduledTasksChecker.checktasks!
      task.reload
      task.update_column(:next_run_date, 1.day.ago)
      task.created_issues.first.assigned_to_id
    end

    assert_equal [3, 2, 3], assignees
    assert_equal 1, task.reload.rotation_index
    assert_nil task.last_error
  end

  def test_checker_uses_the_rotation_position_read_under_the_row_lock
    task = create_rotation_task(rotation_ids: [3, 2], next_run_date: 1.day.ago)

    # Another trigger moved the rotation on between the due-task query and the lock.
    while_locking(task) { Periodictask.where(id: task.id).update_all(rotation_index: 1) }
    ScheduledTasksChecker.checktasks!

    task.reload
    assert_equal 2, task.created_issues.first.assigned_to_id
    assert_equal 0, task.rotation_index
  end

  def test_checker_skips_a_task_another_trigger_ran_before_the_row_lock
    task = create_rotation_task(rotation_ids: [3, 2], next_run_date: 1.day.ago)

    while_locking(task) do
      Periodictask.where(id: task.id).update_all(rotation_index: 1, next_run_date: 1.day.from_now)
    end
    assert_no_difference('Issue.count') { ScheduledTasksChecker.checktasks! }

    assert_equal 1, task.reload.rotation_index
  end

  def test_checker_skips_a_task_deactivated_before_the_row_lock
    task = create_rotation_task(rotation_ids: [3, 2], next_run_date: 1.day.ago)

    while_locking(task) { Periodictask.where(id: task.id).update_all(is_active: false) }
    assert_no_difference('Issue.count') { ScheduledTasksChecker.checktasks! }

    assert_equal 0, task.reload.rotation_index
  end

  def test_checker_skips_a_task_deleted_before_the_row_lock_and_runs_the_others
    deleted = create_rotation_task(subject: 'Deleted meanwhile', next_run_date: 2.days.ago)
    other = create_rotation_task(subject: 'Still there', next_run_date: 1.day.ago)

    while_locking(deleted) { Periodictask.where(id: deleted.id).delete_all }
    assert_difference('Issue.count', 1) { assert_equal 2, ScheduledTasksChecker.checktasks! }

    assert_equal 1, other.reload.created_issues.count
    assert_nil PeriodictaskRun.recent.first.error_messages
  end

  def test_checker_runs_as_the_author_read_under_the_row_lock
    task = create_rotation_task(author_id: 2, next_run_date: 1.day.ago)

    seen = nil
    Periodictask.any_instance.expects(:fill_watchers).with do |_issue|
      seen = User.current.id
      true
    end
    while_locking(task) { Periodictask.where(id: task.id).update_all(author_id: 3) }
    ScheduledTasksChecker.checktasks!

    assert_equal 3, seen
    assert_equal 3, task.reload.created_issues.first.author_id
  end

  def test_checker_skips_a_rotation_user_who_got_locked_after_being_listed
    task = create_rotation_task(rotation_ids: [3, 2], next_run_date: 1.day.ago)
    User.find(3).lock!

    ScheduledTasksChecker.checktasks!

    task.reload
    assert_equal 2, task.created_issues.first.assigned_to_id
    assert_equal 0, task.rotation_index
    assert_nil task.last_error
  end

  def test_editing_the_rotation_keeps_the_same_user_up_next
    task = create_rotation_task(rotation_ids: [3, 2, 4], rotation_index: 1)

    task.update!(rotation_ids: [2, 3])
    assert_equal 0, task.rotation_index

    task.update!(rotation_ids: [4, 3])
    assert_equal 0, task.rotation_index
    assert_equal 4, task.rotation_ids[task.rotation_index]

    task.update!(rotation_ids: [])
    assert_equal 0, task.rotation_index
    assert_not task.rotation?
  end

  def test_editing_the_rotation_follows_the_user_actually_up_next_past_locked_ones
    # Index points at locked user 5, so user 2 is the one actually up next.
    task = create_rotation_task(rotation_ids: [3, 5, 2], rotation_index: 1)
    assert_equal 2, task.next_rotation_user.id

    task.update!(rotation_ids: [3, 2, 5])

    assert_equal 1, task.rotation_index
    assert_equal 2, task.next_rotation_user.id
  end

  def test_copy_from_copies_the_rotation_and_restarts_it
    source = create_rotation_task(rotation_ids: [3, 2], rotation_index: 1)

    copy = Periodictask.new(project: @project, author_id: 3).copy_from(source)

    assert_equal [3, 2], copy.rotation_ids
    assert_equal 0, copy.rotation_index
    assert copy.save
    assert_equal 0, copy.reload.rotation_index
  end

  private

  def create_rotation_task(attrs = {})
    Periodictask.create!({
      project: @project, tracker_id: 1, assigned_to_id: 2, author_id: 2,
      subject: 'Rotation task', interval_number: 1, interval_units: 'month',
      next_run_date: 1.month.from_now
    }.merge(attrs))
  end

  def while_locking(task, &block)
    self.class.before_lock = ->(locked) { block.call if locked.id == task.id }
  end

  # What run_now and the checker do around generate_issue.
  def run_task(task)
    issue = task.generate_issue
    issue.save!
    task.complete_generated_issue(issue)
    task.save!
    issue
  end

  # Mimics the redmine_checklists plugin: a ChecklistTemplate model holding the
  # items as one string per line, and checklists_attributes= on Issue.
  def with_fake_checklists_plugin(template_items)
    template = Struct.new(:template_items).new(template_items)
    Object.const_set(:ChecklistTemplate, Class.new do
      define_singleton_method(:find_by) { |id:| id == 1 ? template : nil }
    end)
    Issue.class_eval { attr_accessor :checklists_attributes }
    Periodictask.stubs(:checklists_plugin_installed?).returns(true)
    yield
  ensure
    Object.send(:remove_const, :ChecklistTemplate)
    Issue.send(:remove_method, :checklists_attributes, :checklists_attributes=)
  end

  # Mimics the API the RedmineUP Tags plugin adds to Issue (acts_as_taggable).
  def with_fake_tagging_plugin
    Issue.class_eval { attr_accessor :tag_list }
    Issue.define_singleton_method(:available_tags) { |*| [] }
    yield
  ensure
    Issue.send(:remove_method, :tag_list, :tag_list=)
    Issue.singleton_class.send(:remove_method, :available_tags)
  end
end
