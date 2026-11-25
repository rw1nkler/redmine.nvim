# Deterministic local test data for redmine.nvim development.
# Run via: bundle exec rails runner /seed/seed.rb
#
# This is executed inside the disposable local Redmine 6.1.4 container only.
# It must never be pointed at a production instance.

if Role.where(builtin: 0).count.zero?
  Redmine::DefaultData::Loader.load("en")
end

DEV_PASSWORD = ENV.fetch("REDMINE_TEST_DEV_PASSWORD", "RedmineNvimDev123!")
OTHER_PASSWORD = ENV.fetch("REDMINE_TEST_OTHER_PASSWORD", "RedmineNvimOther123!")

Setting.rest_api_enabled = "1"
Setting.login_required = "1"

def find_or_create_user(login:, password:, firstname:, lastname:, mail:, admin: false)
  user = User.find_by(login: login)
  return user if user

  user = User.new(
    login: login,
    firstname: firstname,
    lastname: lastname,
    mail: mail,
    admin: admin,
    status: User::STATUS_ACTIVE,
    must_change_passwd: false
  )
  user.password = password
  user.password_confirmation = password
  user.save!
  user
end

developer = find_or_create_user(
  login: "developer",
  password: DEV_PASSWORD,
  firstname: "Dev",
  lastname: "Eloper",
  mail: "developer@example.test"
)

other_user = find_or_create_user(
  login: "another_user",
  password: OTHER_PASSWORD,
  firstname: "Another",
  lastname: "User",
  mail: "another_user@example.test"
)

manager_role = Role.find_by(name: "Manager") || Role.first

def find_or_create_project(identifier:, name:, description:)
  project = Project.find_by(identifier: identifier)
  return project if project

  project = Project.new(identifier: identifier, name: name, description: description)
  project.trackers = Tracker.all
  project.is_public = false
  project.save!
  project.enabled_module_names = %w[issue_tracking]
  project
end

main_project = find_or_create_project(
  identifier: "redmine-nvim-test",
  name: "Redmine.nvim Test Project",
  description: "Main test project for redmine.nvim integration testing."
)
main_project.enabled_module_names = %w[issue_tracking time_tracking]

large_project = find_or_create_project(
  identifier: "redmine-nvim-large",
  name: "Redmine.nvim Large Project",
  description: "Large project used to test pagination."
)

empty_project = find_or_create_project(
  identifier: "redmine-nvim-empty",
  name: "Redmine.nvim Empty Project",
  description: "Empty project with no issues."
)

closed_project = find_or_create_project(
  identifier: "redmine-nvim-closed",
  name: "Redmine.nvim Closed Project",
  description: "Closed (read-only) project."
)

[main_project, large_project, empty_project, closed_project].each do |project|
  [developer, other_user].each do |user|
    next if Member.find_by(project_id: project.id, user_id: user.id)

    Member.create!(project: project, user: user, roles: [manager_role])
  end
end

# A member Redmine won't accept as an assignee ("Assignee is invalid").
observer_role = Role.find_by(name: "Observer") || Role.create!(name: "Observer", assignable: false, permissions: [:view_issues])
observer = find_or_create_user(
  login: "observer",
  password: SecureRandom.hex(16),
  firstname: "Obs",
  lastname: "Erver",
  mail: "observer@example.test"
)
unless Member.find_by(project_id: main_project.id, user_id: observer.id)
  Member.create!(project: main_project, user: observer, roles: [observer_role])
end

closed_project.close unless closed_project.status == Project::STATUS_CLOSED

CATEGORY_NAMES = %w[Authentication Payments Infrastructure Documentation]
CATEGORY_NAMES.each do |name|
  next if IssueCategory.find_by(project_id: main_project.id, name: name)

  IssueCategory.create!(project: main_project, name: name)
end

bug_tracker = Tracker.find_by(name: "Bug")
feature_tracker = Tracker.find_by(name: "Feature")
support_tracker = Tracker.find_by(name: "Support")

status_new = IssueStatus.find_by(name: "New")
status_in_progress = IssueStatus.find_by(name: "In Progress") || IssueStatus.find_by(is_closed: false, name: "Assigned")
status_resolved = IssueStatus.find_by(name: "Resolved")
status_closed = IssueStatus.find_by(is_closed: true) || IssueStatus.find_by(name: "Closed")

priority_low = IssuePriority.find_by(name: "Low")
priority_normal = IssuePriority.find_by(name: "Normal")
priority_high = IssuePriority.find_by(name: "High")

def category(project, name)
  IssueCategory.find_by(project_id: project.id, name: name)
end

ISSUES = [
  { subject: "Implement OAuth refresh", tracker: :bug, status: :new, category: "Authentication", priority: :normal, assignee: :developer, progress: 0 },
  { subject: "Fix token expiration", tracker: :bug, status: :in_progress, category: "Authentication", priority: :high, assignee: :developer, progress: 40 },
  { subject: "Payment timeout", tracker: :bug, status: :in_progress, category: "Payments", priority: :high, assignee: :other_user, progress: 20 },
  { subject: "Improve logging", tracker: :feature, status: :resolved, category: "Infrastructure", priority: :normal, assignee: :developer, progress: 100 },
  { subject: "Update documentation", tracker: :support, status: :closed, category: "Documentation", priority: :low, assignee: :other_user, progress: 100 },
  { subject: "Authentication callback", tracker: :bug, status: :new, category: "Authentication", priority: :normal, assignee: :developer, progress: 0 },
  { subject: "Retry failed payments", tracker: :feature, status: :in_progress, category: "Payments", priority: :normal, assignee: :developer, progress: 60 }
]

TRACKERS = { bug: bug_tracker, feature: feature_tracker, support: support_tracker }
STATUSES = { new: status_new, in_progress: status_in_progress, resolved: status_resolved, closed: status_closed }
PRIORITIES = { low: priority_low, normal: priority_normal, high: priority_high }
ASSIGNEES = { developer: developer, other_user: other_user }

created_issues = {}

ISSUES.each do |attrs|
  existing = Issue.find_by(project_id: main_project.id, subject: attrs[:subject])
  if existing
    created_issues[attrs[:subject]] = existing
    next
  end

  issue = Issue.new(
    project: main_project,
    tracker: TRACKERS.fetch(attrs[:tracker]),
    subject: attrs[:subject],
    description: "Seed description for #{attrs[:subject]}.",
    author: developer,
    status: STATUSES.fetch(attrs[:status]),
    priority: PRIORITIES.fetch(attrs[:priority]),
    category: category(main_project, attrs[:category]),
    assigned_to: ASSIGNEES.fetch(attrs[:assignee]),
    done_ratio: attrs[:progress]
  )
  issue.save!
  created_issues[attrs[:subject]] = issue
end

# Journal / note history on "Fix token expiration"
token_issue = created_issues["Fix token expiration"]

def add_note(issue_id, user, notes, days_ago)
  issue = Issue.find(issue_id)
  return if issue.journals.any? { |j| j.notes == notes }

  issue.init_journal(user, notes)
  issue.save!
  journal = issue.journals.reload.last
  journal.update_column(:created_on, days_ago.days.ago)
end

add_note(token_issue.id, developer, "Started investigating the problem.", 3)
add_note(token_issue.id, other_user, "I can reproduce this on staging.", 2)
add_note(token_issue.id, developer, "Implemented the initial fix.\n\nStill need integration tests before this can be closed.", 1)

# Large project: 200+ issues for pagination testing.
existing_large_count = Issue.where(project_id: large_project.id).count
if existing_large_count < 220
  (existing_large_count + 1..220).each do |n|
    Issue.create!(
      project: large_project,
      tracker: bug_tracker,
      subject: "Large project issue #{n}",
      description: "Seed issue #{n} for pagination testing.",
      author: developer,
      status: n.even? ? status_new : status_in_progress,
      priority: priority_normal,
      done_ratio: 0
    )
  end
end

developer.reload
puts "DEVELOPER_API_KEY=#{developer.api_key}"
puts "SEED_COMPLETE"
