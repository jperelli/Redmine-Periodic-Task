# Changelog

## Unreleased

### Fixes

- Generated issues (and their subtasks) compute `start_date`, `due_date` and date macros in the user's configured Redmine time zone (falling back to the server local time zone) instead of UTC, fixing dates being off by a day in time zones behind or ahead of UTC ([#196](https://github.com/jperelli/Redmine-Periodic-Task/issues/196)) (@jperelli)

## v7.3.0 - 2026-12-09

### Features

- Subtasks have every issue field of the task template: private, description (with the same variables as the subject), status, priority, category, target version, start and due date, % done, watchers, checklist template, tags, files of the task and custom fields. Each one is edited as an indented issue form instead of a table row ([#194](https://github.com/jperelli/Redmine-Periodic-Task/issues/194)) (@jperelli)
- *Create periodic task from this issue* also copies the public child issues of the issue in the same project as subtasks, with their fields and custom fields, and its relations to other issues, except *copied to/from* ([#194](https://github.com/jperelli/Redmine-Periodic-Task/issues/194)) (@jperelli)

## v7.2.2 - 2026-10-07

### Features

- `rake redmine:check_periodictasks VERBOSE=1` prints one summary line per run on stdout (`<time> periodictask: N task(s) due, N issue(s) created`, zero included); without it the task stays silent on success. Errors of a run are now always written to stderr, so cron mails them ([#179](https://github.com/jperelli/Redmine-Periodic-Task/issues/179)) (@jperelli)

### Fixes

- No more `warning: already initialized constant RedminePeriodictask::WebScheduler::MODES` when the plugin directory is a symlink (Debian layout): `init.rb` loaded its files once through the symlink and once through its target ([#179](https://github.com/jperelli/Redmine-Periodic-Task/issues/179)) (@jperelli)

## v7.2.1 - 2026-10-06

### Fixes

- `rake redmine:check_periodictasks` loads `ScheduledTasksChecker` from the plugin file itself when the autoloader does not know it, so the task works even when Redmine picks the rake file up from a different copy than the one it registered (Debian packages: rake globs `/usr/share/redmine/plugins/` while plugins load from `/var/lib/redmine/<instance>/plugins/`); README explains the layout that keeps the rake task reachable ([#179](https://github.com/jperelli/Redmine-Periodic-Task/issues/179)) (@jperelli)
- Issues generated within the same second (e.g. *Run now* clicked twice, cron and the web scheduler firing together) are ordered newest first by id, so the latest generated issue and the assignee rotation shown for it are the right ones ([#192](https://github.com/jperelli/Redmine-Periodic-Task/pull/192)) (@jperelli)

## v7.2.0 - 2026-09-17

### Features

- Import tasks from ics: upload a calendar file in *Administration → Periodic Tasks*, pick a project per row and create the periodic tasks **requires migration** ([#182](https://github.com/jperelli/Redmine-Periodic-Task/issues/182)) (@jperelli)
- Import tasks from JSCalendar (RFC 8984): the *Import* menu of the import page offers one entry per format, `.ics` or `.json` (@jperelli)
- Import tasks from a crontab: third entry of the *Import* menu, one task per `m h dom mon dow command` line (@jperelli)
- Export tasks to ics: checkboxes on the rows of the task lists (project tab and *Administration → Periodic Tasks*) and an *Actions → Export to ics* menu that downloads the checked tasks as an iCalendar file, one recurring to-do per task (@jperelli)
- Export tasks to JSCalendar (RFC 8984): *Actions → Export to jscal* downloads the checked tasks as a JSON `Group` of `Task` objects with recurrence rules (@jperelli)
- Export tasks to a crontab: *Actions → Export to crontab* downloads the checked tasks as `m h dom mon dow  subject` lines, the description as comments above each job; what cron cannot express is noted in a comment (@jperelli)

### Fixes

- The time zone label next to *Next run date* shows the offset in force today, DST included, e.g. `(GMT+02:00 CEST) Bern` instead of the standard-time `(GMT+01:00) Bern` while the value was already read as +02:00 ([#185](https://github.com/jperelli/Redmine-Periodic-Task/issues/185)) (@jperelli)

## v7.1.1 - 2026-09-11

### Fixes

- `rake redmine:check_periodictasks` explains what to do instead of failing with `uninitialized constant ScheduledTasksChecker` when the plugin sits in `plugins/` but Redmine loads plugins from another directory (Debian packages: `/var/lib/redmine/<instance>/plugins`); README section on Debian installs ([#179](https://github.com/jperelli/Redmine-Periodic-Task/issues/179)) (@jperelli)

## v7.1.0 - 2026-09-06

### Features

- Cron-less scheduling: a plugin setting runs the checker in the background from ordinary Redmine requests, throttled by an interval and a DB lock **requires migration** ([#154](https://github.com/jperelli/Redmine-Periodic-Task/pull/154)) (@jperelli)
- `GET|POST /periodictask/check?key=<sys API key>` endpoint to trigger the checker from an external scheduler ([#154](https://github.com/jperelli/Redmine-Periodic-Task/pull/154)) (@jperelli)
- Scheduler log on the plugin configuration page (last 50 runs, idle runs grouped) with a *Run checker now* button **requires migration** ([#154](https://github.com/jperelli/Redmine-Periodic-Task/pull/154)) (@jperelli)
- REST API (JSON/XML): list, show, create, update, delete and `run_now` under `/projects/:project_id/periodictask`, plus `/admin/periodictasks.json` ([#174](https://github.com/jperelli/Redmine-Periodic-Task/pull/174)) (@jperelli)
- End condition: `Ends` on a date and/or after N scheduled runs, shown in the lists, the detail page and the API **requires migration** ([#176](https://github.com/jperelli/Redmine-Periodic-Task/pull/176)) (@jperelli)
- `Previous issue open` setting: create anyway, skip the occurrence, close the previous issue first or wait and restart from its closing date ([doc](doc/if-previous-open.md)) **requires migration** ([#173](https://github.com/jperelli/Redmine-Periodic-Task/pull/173)) (@jperelli)
- Preview of the next occurrences: rule as a sentence, next 5 run days and a mini calendar on the task page, live in the form ([#170](https://github.com/jperelli/Redmine-Periodic-Task/pull/170)) (@jperelli)
- Per-task `Non-working days` option moving a run that falls on a non-working day to the next or previous working day **requires migration** ([#171](https://github.com/jperelli/Redmine-Periodic-Task/pull/171)) (@jperelli)
- `Assignee rotation`: generated issues are assigned in turn to an ordered list of members (duty roster) **requires migration** ([#169](https://github.com/jperelli/Redmine-Periodic-Task/pull/169)) (@jperelli)
- Attachments on periodic tasks, copied onto every generated issue and by the `Copy` action ([#172](https://github.com/jperelli/Redmine-Periodic-Task/pull/172)) (@jperelli)
- `**PREVIOUS_ISSUE**` variable and a *Previous generated issue* relation target linking each issue to the previous occurrence ([#168](https://github.com/jperelli/Redmine-Periodic-Task/pull/168)) (@jperelli)
- `Periodic task` issue filter and column, a recurrence marker next to generated issues and an *All issues generated by this task* link ([#175](https://github.com/jperelli/Redmine-Periodic-Task/pull/175)) (@jperelli)
- `Create periodic task from this issue` link on the issue page, prefilling the new task form ([#167](https://github.com/jperelli/Redmine-Periodic-Task/pull/167)) (@jperelli)
- `Copy` action prefilling the new task form from an existing task, inspired by [@vegaminer](https://github.com/vegaminer)'s fork ([#163](https://github.com/jperelli/Redmine-Periodic-Task/pull/163)) (@jperelli)
- `Administration` > `Periodic Tasks` page listing the tasks of every project, inspired by [@rkteam](https://github.com/rkteam)'s fork ([#162](https://github.com/jperelli/Redmine-Periodic-Task/pull/162)) (@jperelli)
- `Active` flag to disable a task without deleting it (`Run now` still works) **requires migration**, inspired by [@Luckyvb](https://github.com/Luckyvb)'s and [@rkteam](https://github.com/rkteam)'s forks ([#161](https://github.com/jperelli/Redmine-Periodic-Task/pull/161)) (@jperelli)
- Configurable `Target version` for the generated issues **requires migration** ([#161](https://github.com/jperelli/Redmine-Periodic-Task/pull/161)) (@jperelli)
- Shifted date macros `**NEXT_MONTH**`, `**NEXT_WEEK**`, `**NEXT_WEEKISO**`, `**NEXT_MONTHNAME**` and the year companions `**NEXT_MONTH_YEAR**`, `**NEXT_WEEK_YEAR**`, `**NEXT_WEEKISO_YEAR**`, `**PREVIOUS_MONTH_YEAR**`, `**WEEKISO_YEAR**`, from [@tq89](https://github.com/tq89)'s fork ([#153](https://github.com/jperelli/Redmine-Periodic-Task/pull/153))
- Day offset on the date variables (`**DAY-1**`, `**MONTHNAME+10**`), inspired by [@ash-r1](https://github.com/ash-r1)'s fork ([#159](https://github.com/jperelli/Redmine-Periodic-Task/pull/159)) (@jperelli)
- Vietnamese (`vi`) translation, adapted from [@tq89](https://github.com/tq89)'s fork ([#160](https://github.com/jperelli/Redmine-Periodic-Task/pull/160)) (@jperelli)

### Fixes

- Task pages only find tasks of the project in the URL: a member of one project could open, edit, run or delete the tasks of any other project by id ([#165](https://github.com/jperelli/Redmine-Periodic-Task/pull/165)) (@jperelli)
- A run locks the task row and re-checks that it is still due, so simultaneous triggers (cron, web scheduler, endpoint, `Run now`) no longer create two issues for one occurrence ([#169](https://github.com/jperelli/Redmine-Periodic-Task/pull/169)) ([#176](https://github.com/jperelli/Redmine-Periodic-Task/pull/176)) (@jperelli)
- `business day` intervals and due dates follow Redmine's *Non-working days* setting instead of the `business_time` gem's Monday–Friday; the gem is gone and due dates in business days were counted in calendar days ([#171](https://github.com/jperelli/Redmine-Periodic-Task/pull/171)) (@jperelli)
- `business day` intervals keep the scheduled time of day and no longer skip a day ([#79](https://github.com/jperelli/Redmine-Periodic-Task/issues/79), idea from [@chris85618](https://github.com/chris85618)'s fork) ([#155](https://github.com/jperelli/Redmine-Periodic-Task/pull/155))
- A `day`, `month` or `year` task checked at exactly its scheduled time moves to the following occurrence like the other units ([#170](https://github.com/jperelli/Redmine-Periodic-Task/pull/170)) (@jperelli)
- `**PREVIOUS_MONTH**`/`**YEAR**` and `**WEEKISO**`/`**YEAR**` rendered an inconsistent year around New Year; see the year companions above ([#153](https://github.com/jperelli/Redmine-Periodic-Task/pull/153))
- The assignee is optional: unassigned tasks follow Redmine's default assignee rules ([#166](https://github.com/jperelli/Redmine-Periodic-Task/pull/166)) (@jperelli)
- The category is optional in the form too, as it already was in the model and the API (@jperelli)
- The REST API renders `if_previous_open`, `last_skipped_issue`/`last_skipped_at` and `effective_next_run_date` (@jperelli)
- The checker restores the request locale after running, so *Run checker now* flashes in the admin's language ([#165](https://github.com/jperelli/Redmine-Periodic-Task/pull/165)) (@jperelli)
- Disabled and last-error markers were invisible on Redmine 6+/7; they now use the sprite icons, also in the admin list ([#165](https://github.com/jperelli/Redmine-Periodic-Task/pull/165)) (@jperelli)
- Sort `business day` intervals by duration in the project list ([#165](https://github.com/jperelli/Redmine-Periodic-Task/pull/165)) (@jperelli)
- Apply the `Project` patch (`has_many :periodictasks, dependent: :destroy`) at plugin load; the nested `to_prepare` never ran outside code reloading ([#154](https://github.com/jperelli/Redmine-Periodic-Task/pull/154)) (@jperelli)

## v7.0.0 - 2026-09-03

### Features

- Support Redmine 7.0 (Rails 8.1 / Ruby 4.0) (@jperelli)
- Add configurable `subtasks` and `related issues`: each generated issue gets the configured child issues and relations **requires migration** (@jperelli)
- Add spanish translation ([#136](https://github.com/jperelli/Redmine-Periodic-Task/pull/136)) (@lupa18)
- Add Traditional Chinese (`zh-TW`) translation ([#135](https://github.com/jperelli/Redmine-Periodic-Task/pull/135)) (@chris85618)
- Add configurable `% Done` shown with Redmine's progress bar in the detail page **requires migration** (@jperelli)
- Add Google Calendar-style recurrence: weekly tasks can repeat on several weekdays and monthly tasks on the 1st..5th (or last) occurrence of one or more weekdays, e.g. the 3rd Wednesday of every month **requires migration** ([#50](https://github.com/jperelli/Redmine-Periodic-Task/issues/50)) (@jperelli)
- Add [doc/recurrence-design.md](doc/recurrence-design.md) explaining how the next run date is calculated, linked with a help icon from the task form and from the last error message (@jperelli)
- Add the missing translations for the `Run now` button and the plugin credit in all locales (@jperelli)

### Fixes

- Localize the project menu tab, module name and permission name instead of hardcoding `Periodic Task` (@jperelli)

### Chore

- Add Redmine 7.0 to the CI test matrix and bump the dev docker image to 7.0 (@jperelli)
- Replace the removed `bundle install --with` flag with `BUNDLE_WITH` in the Dockerfiles, required by Bundler 4 shipped with Redmine 7.0 (@jperelli)

## v6.3.0 - 2026-09-03

### Features

- Add configurable issue `status` **requires migration** (@jperelli)
- Show the configured default `priority` in form and detail labels (@jperelli)
- Add RedmineUP Tags plugin support: configured tags are added to generated issues **requires migration** (#138)

### Fixes

- Generate scheduled issues as the task author (`User.current`) so permission-based validations from other plugins, e.g. Luxury Buttons tracker roles, pass under cron/rake (#67)
- Use the user's time zone for `next run date` and show it next to the input (@jperelli, #137)

## v6.2.0 - 2026-06-30

### Features

- Add created/updated timestamps to periodictask and generated issues are linked back to their periodic task **requires migration** (@jperelli)
- Add a journal table to see the actions in user and project *activity* page **requires migration** (@jperelli)
- New detail page showing its configuration and the history of issues it has generated. (@jperelli)
- Modernize the list view to match Redmine's issue list: more columns, sortable headers, and a three-dots actions menu (@jperelli)
- Modernize the create/edit form to match Redmine's create/edit forms: same labels and order, reused components (@jperelli)
- Show an "Automatically created by periodic task #n" note on the detail page of issues generated by a periodic task, linking back to the task (@jperelli)
- Add run now action button to generate an issue from the template online (@jperelli)

### Fixes

- Enforce project permissions on the periodic task controller so only members with the `:periodictask` permission can list, create or edit tasks (@jperelli)
- Localize the interval/due-date unit dropdowns per request instead of freezing them to the boot-time default locale (@jperelli)
- Remove leftover Prototype `onclick` from the task list edit link that referenced a non-existent element (@jperelli)
- Sync the `subject_variables` help text across all locales with the actually supported macros (@jperelli)

### Chore

- Store custom field values as JSON instead of YAML, removing a Rails 7.1+ deprecation **requires migration** (@jperelli)
- Add seed data to ./provision.sh so that we get periodictasks and issues created for developing faster (@jperelli)
- Improve fixtures data (@jperelli)
- Collapse the duplicate `load_users`/`load_watchers` controller filters into a single member lookup (@jperelli)
- Remove the unused `find_periodictask` controller method (@jperelli)
- Remove deprecated version from docker-compose (@jperelli)
- Improve Readme install instructions (@jperelli)
- Add RuboCop config and a lint job to CI to enforce code style for contributors (@jperelli)
- Add tests suite to run in multiple versions of redmine in CI (@jperelli)
- Add screenshots to readme (@jperelli) 

## v6.1.3 - 2026-05-08

### Fixes

- Fix edit page crash when `watcher_user_ids` is `nil` in legacy records ([#134](https://github.com/jperelli/Redmine-Periodic-Task/issues/134)) (@jperelli)

## v6.1.2 - 2026-04-10

### Fixes

- fix Custom Fields aren't read from the DB ([#131](https://github.com/jperelli/Redmine-Periodic-Task/issues/131)) (@jperelli)

### Chores

- Add bulgarian translation ([#132](https://github.com/jperelli/Redmine-Periodic-Task/pull/132)) (@jwalkerbg)

## v6.1.1 - 2026-04-07

### Fixes

- Migration fails for mysql watcher_user_ids json default value ([#130](https://github.com/jperelli/Redmine-Periodic-Task/issues/130)) (@jperelli)

## v6.1.0 - 2026-04-07

> warning: This version requires migrations to be run. Remember to run:
> bundle exec rake redmine:plugins:migrate NAME=periodictask RAILS_ENV=production

### Features

- Using timezones other than UTC is now possible ([#25](https://github.com/jperelli/Redmine-Periodic-Task/issues/25)) (@jperelli)
- Add parent task support ([#107](https://github.com/jperelli/Redmine-Periodic-Task/issues/107), [#108](https://github.com/jperelli/Redmine-Periodic-Task/issues/108), [#116](https://github.com/jperelli/Redmine-Periodic-Task/issues/116))  (@jperelli)
- Add QUARTER variable to use in subject and description ([#101](https://github.com/jperelli/Redmine-Periodic-Task/issues/101)) (@jperelli)
- Add WEEKISO variable to use in subject and description ([#92](https://github.com/jperelli/Redmine-Periodic-Task/issues/92)) (@jperelli)
- Add field priority to periodic tasks ([#56](https://github.com/jperelli/Redmine-Periodic-Task/issues/56), [#127](https://github.com/jperelli/Redmine-Periodic-Task/issues/127)) (@jperelli)
- Add field watchers to periodic tasks ([#52](https://github.com/jperelli/Redmine-Periodic-Task/issues/52)) (@jperelli)

### Fixes

- Next run date constantly increasing ([#79](https://github.com/jperelli/Redmine-Periodic-Task/issues/79))
- PREVIOUS_MONTH variable not working correctly ([#118](https://github.com/jperelli/Redmine-Periodic-Task/issues/118), [#126](https://github.com/jperelli/Redmine-Periodic-Task/issues/126))
- Compatibility with redmine 6.1, attr_protected issue ([#129](https://github.com/jperelli/Redmine-Periodic-Task/issues/129))

### Chores

- Code formatted with RuboCop (@jperelli)
- Add plugin tests (@jperelli)
- Add github CI configuration to run tests on each commit (@jperelli)
- Update README.md and add badge (@jperelli)
- Add CHANGELOG.md (@jperelli)
- Improve all locales (@jperelli)
- Add translation for portuguese (@jperelli)
- Add translation for croatian ([#123](https://github.com/jperelli/Redmine-Periodic-Task/issues/123)) (@jperelli)
- Add translation for polish ([#77](https://github.com/jperelli/Redmine-Periodic-Task/issues/77)) (@jperelli)
- Add translation for ukranian (@jperelli)

## v6.0.0 - 2025-01-11

### Features

- Upgraded to be used with redmine 6 (@jperelli)

## v5.0.0 - 2024-04-24

### Features

- Upgraded to be used with redmine 5 (@jperelli)
  
### Chores

- Update README.md (@jperelli)
- Update ru.yml (@oleg-kolzhanov)

## v4.1.0 - 2019-03-04

### Features

- Support issue custom fields (#16) (@s-andy)
- Save issue creation errors to show them in UI later (@s-andy)

### Fixes

- Delete periodic tasks when their project is destroyed (#76) (@s-andy)
- Eliminate duplicate loading of Rails environment (@yzzy)
- Fix Gemfile (@s-andy)

### Chores

- Update ja.yml (@tatsuyaueda)
- Decrease Codacy complexity (@yzzy)
- Redmine 4.0-stable for Travis CI (@yzzy)
- Some model refactoring (@yzzy)
- Restore Redmine v2 compatibility (@yzzy)

## v4.0.0 - 2019-01-15

### Features

- Quick'n'dirty fix for Redmine v4 compatibility (@yzzy)

### Fixes

- Rake task email notifying fixed (@yzzy)
  
### Chores

- Change support table for master branch (@jperelli)
- Travis CI config (@yzzy)
- Remove Gemfile.lock (@yzzy)
- fixing port-number in README (klemens)

## v3.3.1 - 2018-09-25

### Fixes

- Fixed compatibility with RedmineUP Checklist plugin (light version) (@yzzy)

## v3.3.0 - 2018-09-11

### Features

- fix #49 Add Estimated Time field (@jperelli)

### Fixes

- fix #83 support for redmineUP checklists plugin (@jperelli)
- Fix bug with issues without descriptions (@alexandermeindl)
- Remove gem file version, because this version blocks other redmine plugins to use other versions (@alexandermeindl)
- Fixed delete confirmation message in list view (@alexandermeindl)
- fixed html error in form template (@alexandermeindl)
- fixed interval_number bug (@alexandermeindl)
- Bang added to issue.save! (@davidegiacometti)

### Chores

- Italian translation added (@davidegiacometti)
- spelling fix (klemens)
- add info for donating (@jperelli)

## v3.2.1 - 2017-02-18

### Chores

- Fixes #62 add locales for labels: author, tracker (@jperelli)

## v3.2.0 - 2017-02-12

### Features

- Fixes #57 add suport for DAY variable (@jperelli)
- Add '**PREVIOUS_MONTH**'. (@msysh)

### Fixes

- Fixes #48, disabling possibility to save interval=0, never try to divide by zero! (@jperelli)
- Save Time.now in a variable, to use always the same value (@jperelli)
- Fixes #55 Interval without weekend days (@jperelli)
- Fix typo (@jperelli)

### Chores

- Add locale 'ja'. (@msysh)
- Create zh.yml (@tomora)
- Removing print that wasn't needed (@jperelli)
- Update rvm version (@jperelli)
- Adding a Vagrantfile with provisioner to rapid develop without having redmine installed (@jperelli)
- Redmine version in README description (@jperelli)
- Remove not needed file (@jperelli)
- Add source to Gemfile to work on travis (@jperelli)

## v3.1.2 - 2016-01-06

### Features

- Add previous monthname to variable output (to complete #36) (@mape2k)
  
### Fixes

- Copy subject/description before replacing variables. Otherwise variables will be also replaced in task. (@mape2k)

### Chores

- Update README.md (@jperelli)

## v3.1.1 - 2015-10-27

### Features

- Previous month and variables in description (@jperelli)

### Fixes

- wrong label (@jperelli)

### Chores

- Create ru.yml (@jperelli)
- Comment minor modification (@jperelli)
- Fixes #32 error in cron documentation (@jperelli)

## v3.1.0 - 2015-10-07

### Features

- Add issue category to periodic tasks (Urs Joss)

### Chores

- Localization Create tr.yml (@atopcu)
- refs #27 trying to fix the fixture failure (@jperelli)
- refs #27 remove the Engines var (@jperelli)
- refs #27 changing path to test_helper (@jperelli)
- refs #27 matching plugin name (@jperelli)
- refs #27 trying to get travis to work (@jperelli)

## v3.0.3 - 2015-09-15

### Fixes

- Fix for issue #23 (@jperelli)

## v3.0.2 - 2015-06-17

### Fixes

- fix: delete a periodic task (@marczona)

## v3.0.1 - 2015-06-11

### Features

- Allow assigning to groups and fix some typos (@mape2k)
  
## v3.0.0 - 2015-05-13

### Features

- Support redmine 3, preserving compatibility with redmine 2 (@s2chmich)
- Allow to add creation date as start date (@mape2k)
- Allow to add due date dependent on start date (@mape2k)
- Allow to add description to new tickets (@mape2k)
- Allow to use date-related information for subject using variables (@mape2k)

### Fixes

- Fixes #14: migration not working for postgres (@jperelli)
- Calculate new run date based on old run date not on current time (@mape2k)
- fixes #6 (@jperelli)
- Fixes #5 (@jperelli)

### Chores

- localization improvements (@cforce, @mape2k)
- Readme updates (@jperelli)

## v2.0.0 - 2013-01-25

### Features

- Initial support for redmine 2 (@jperelli)

## v1.0.1 - 2013-01-24

### Features

- Completed support to use datetime scheduling as well as the date (@jperelli)

### Chores

- Created Module (@csfreak)

## v1.0.0 - 2011-10-18

### Fixes

- fixes #3 remove the stupid find_by_sql (@myneid)
- fixes #1 updating a periodic task actually updates it WOW! (@myneid)

### Chores

- cleaning up a bit and removing vim temp files (@myneid)
- small change in readme (@myneid)

## v0.1.0 - 2011-09-26

### Features

- Initial version (@myneid)
