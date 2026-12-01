# Seed GitLab for the demo. Runs inside the GitLab pod via `gitlab-rails runner -`.
# The seed Job prepends: APPS, DEMO_GROUP, DEMO_REPO, DEV_GROUP, SYSTEM_HOOK_URL,
# DEVSPACES_URL, DEVSPACES_SECRET_EXISTS, CURRENT_TOKEN, FILES, TEMPLATES_SRC (a folder in
# the GitLab pod, or empty), TEMPLATES_GROUP, TEMPLATES_REPO, TEMPLATES_REVISION,
# CURRENT_HOOKS_TOKEN, WORKFLOW_GROUP and WORKFLOWS_SRC (Orchestrator workflow repos).
# Idempotent: existing groups, projects and a still-valid token are left alone; the
# demo-layer repo is only updated while it holds nothing but seed commits.

root = User.find_by_username('root') or raise 'root user not found'
org_id = begin
  Organizations::Organization.default_organization&.id
rescue StandardError
  nil
end
log = ->(msg) { puts "seed: #{msg}" }

# People sign in through Keycloak; no self sign-up.
settings = ApplicationSetting.current
if settings.signup_enabled
  settings.update!(signup_enabled: false)
  log.call('disabled sign-up')
end

ensure_group = lambda do |path|
  group = Group.find_by_full_path(path)
  next group if group

  params = { name: path, path: path, visibility_level: Gitlab::VisibilityLevel::PUBLIC }
  params[:organization_id] = org_id if org_id
  res = Groups::CreateService.new(root, params).execute
  group = res.respond_to?(:payload) ? res.payload[:group] : res
  raise "group #{path}: #{group&.errors&.full_messages&.join(', ')}" unless group&.persisted?

  log.call("created group #{path}")
  group
end

demo = ensure_group.call(DEMO_GROUP)
ensure_group.call(DEV_GROUP)

# Push and tag events -> Tekton EventListener (CI and promotion for software-template repos).
# A system hook (not per-project webhooks) because no scaffolder action creates webhooks.
unless SYSTEM_HOOK_URL.to_s.empty?
  # The URL points into the cluster network, which GitLab blocks unless the host is allowed.
  hook_host = URI.parse(SYSTEM_HOOK_URL).host
  allowed = Array(settings.outbound_local_requests_whitelist)
  unless allowed.include?(hook_host)
    settings.update!(outbound_local_requests_whitelist: allowed + [hook_host])
    log.call("allowed outbound requests to #{hook_host}")
  end
  settings.update!(allow_local_requests_from_system_hooks: true) unless settings.allow_local_requests_from_system_hooks
  # the URL is stored encrypted, so match in Ruby rather than in SQL
  hook = SystemHook.all.find { |h| h.url == SYSTEM_HOOK_URL } || SystemHook.new(url: SYSTEM_HOOK_URL)
  hook.organization_id ||= org_id if org_id && hook.respond_to?(:organization_id=)
  hook.assign_attributes(push_events: true, tag_push_events: true, merge_requests_events: false,
                         repository_update_events: false, enable_ssl_verification: false)
  if hook.new_record? || hook.changed?
    hook.save!
    log.call("system hook for push and tag events -> #{SYSTEM_HOOK_URL}")
  end
end

# OAuth application for Dev Spaces (clone/push with the user's GitLab identity). GitLab
# shows the secret only at creation, so recreate it when the cluster Secret is missing.
unless DEVSPACES_URL.to_s.empty?
  app_class = defined?(Authn::OauthApplication) ? Authn::OauthApplication : Doorkeeper::Application
  app_name = 'OpenShift Dev Spaces'
  if DEVSPACES_SECRET_EXISTS && app_class.find_by(name: app_name)
    log.call('Dev Spaces OAuth application exists')
  else
    app_class.where(name: app_name).destroy_all
    attrs = { name: app_name, redirect_uri: "#{DEVSPACES_URL}/api/oauth/callback",
              scopes: 'api write_repository openid', confidential: true }
    attrs[:trusted] = true if app_class.column_names.include?('trusted')
    attrs[:organization_id] = org_id if org_id && app_class.column_names.include?('organization_id')
    app = app_class.create!(attrs)
    secret = (app.respond_to?(:plaintext_secret) && app.plaintext_secret) || app.secret
    puts "DEVSPACES_OAUTH=#{app.uid}:#{secret}"
    log.call('created the Dev Spaces OAuth application')
  end
end

# Demo layer repository (public: Argo CD reads it without credentials; no secrets in it).
full_path = "#{DEMO_GROUP}/#{DEMO_REPO}"
project = Project.find_by_full_path(full_path)
unless project
  params = { name: DEMO_REPO, path: DEMO_REPO, namespace_id: demo.id,
             visibility_level: Gitlab::VisibilityLevel::PUBLIC }
  params[:organization_id] = org_id if org_id
  project = Projects::CreateService.new(root, params).execute
  raise "project #{full_path}: #{project.errors.full_messages.join(', ')}" unless project.persisted?

  log.call("created project #{full_path}")
end
# Seed content: created in an empty repo, and kept up to date (created/updated files,
# nothing deleted) as long as every commit is a seed commit. Once someone else commits,
# the demo layer belongs to them and is left alone.
seed_msg = 'Seed the demo layer'
repo = project.repository
wanted = FILES.transform_values { |c| c.gsub('__APPS_DOMAIN__', APPS) }
if repo.empty?
  actions = wanted.sort.map { |path, content| { action: :create, file_path: path, content: content } }
  repo.commit_files(root, branch_name: 'main', message: seed_msg, actions: actions)
  project.change_head('main') if project.respond_to?(:change_head)
  log.call("seeded #{full_path} with #{actions.size} files")
elsif repo.commits('main', limit: 1000).all? { |c| c.safe_message.to_s.start_with?(seed_msg) }
  actions = wanted.sort.filter_map do |path, content|
    blob = repo.blob_at('main', path)
    if blob.nil?
      { action: :create, file_path: path, content: content }
    else
      blob.load_all_data!
      { action: :update, file_path: path, content: content } if blob.data.b != content.b
    end
  end
  if actions.empty?
    log.call("#{full_path} matches the seed")
  else
    repo.commit_files(root, branch_name: 'main', message: "#{seed_msg} (update)", actions: actions)
    log.call("updated #{full_path}: #{actions.map { |a| a[:file_path] }.join(', ')}")
  end
else
  log.call("#{full_path} has commits besides the seed; not touched")
end

# Release events -> the same EventListener (a GitLab release promotes to prod). System hooks
# don't carry release events, so every repo in DEV_GROUP gets a project webhook. Existing
# repos get it here; new ones from the EventListener (first push), which uses the token of
# the bot below: Maintainer of DEV_GROUP only (project hooks need Maintainer), not an admin.
unless SYSTEM_HOOK_URL.to_s.empty?
  dev_group = Group.find_by_full_path(DEV_GROUP)
  # (the EventListener host is on the outbound allowlist set above, which covers webhooks)
  release_hook = lambda do |project|
    next if project.hooks.any? { |h| h.url == SYSTEM_HOOK_URL }

    project.hooks.create!(url: SYSTEM_HOOK_URL, releases_events: true, push_events: false,
                          tag_push_events: false, merge_requests_events: false,
                          enable_ssl_verification: false)
    log.call("release webhook for #{project.full_path}")
  end
  dev_group.projects.each { |pr| release_hook.call(pr) }

  bot_name = 'rhdh-ci-hooks'
  bot = User.find_by_username(bot_name)
  unless bot
    pw = SecureRandom.base64(32)
    params = { username: bot_name, email: "#{bot_name}@demo.example", name: 'CI webhooks (rhdh-demo)',
               password: pw, password_confirmation: pw, password_automatically_set: true,
               skip_confirmation: true }
    params[:organization_id] = org_id if org_id
    res = Users::CreateService.new(root, params).execute
    bot = res.respond_to?(:payload) ? res.payload[:user] : res
    raise "user #{bot_name}: #{bot&.errors&.full_messages&.join(', ') || res.try(:message)}" unless bot&.persisted?

    log.call("created user #{bot_name}")
  end
  if dev_group.max_member_access_for_user(bot) < Gitlab::Access::MAINTAINER
    dev_group.add_member(bot, Gitlab::Access::MAINTAINER)
    log.call("#{bot_name} is Maintainer of #{DEV_GROUP}")
  end
  htoken = (PersonalAccessToken.find_by_token(CURRENT_HOOKS_TOKEN) rescue nil) unless CURRENT_HOOKS_TOKEN.to_s.empty?
  if htoken&.active? && htoken.user_id == bot.id
    log.call('CI webhook token still valid')
  else
    bot.personal_access_tokens.where(name: bot_name).each { |t| t.revoke! rescue nil }
    attrs = { name: bot_name, scopes: %w[api], expires_at: 364.days.from_now.to_date }
    pat = begin
      bot.personal_access_tokens.create!(org_id ? attrs.merge(organization_id: org_id) : attrs)
    rescue ActiveModel::UnknownAttributeError, ActiveRecord::UnknownAttributeError
      bot.personal_access_tokens.create!(attrs)
    end
    puts "CI_HOOKS_TOKEN=#{pat.token}"
    log.call('created a new CI webhook token')
  end
end

# Keeps a public GitLab repo identical to platform folders (later folders win on the same
# path; files created, updated and deleted) as long as every commit is a seed commit (msg);
# after someone else commits it is left alone. __APPS_DOMAIN__ becomes the apps domain.
sync_repo = lambda do |group_path, repo_name, sources, msg|
  rgroup = ensure_group.call(group_path)
  rpath = "#{group_path}/#{repo_name}"
  rproject = Project.find_by_full_path(rpath)
  unless rproject
    params = { name: repo_name, path: repo_name, namespace_id: rgroup.id,
               visibility_level: Gitlab::VisibilityLevel::PUBLIC }
    params[:organization_id] = org_id if org_id
    rproject = Projects::CreateService.new(root, params).execute
    raise "project #{rpath}: #{rproject.errors.full_messages.join(', ')}" unless rproject.persisted?

    log.call("created project #{rpath}")
  end
  rrepo = rproject.repository
  wanted = {}
  sources.each do |src|
    Dir.glob('**/*', File::FNM_DOTMATCH, base: src)
       .select { |f| File.file?(File.join(src, f)) && !f.split('/').include?('.git') }
       .each do |f|
      data = File.binread(File.join(src, f))
      text = data.dup.force_encoding('UTF-8')
      data = text.gsub('__APPS_DOMAIN__', APPS).b if text.valid_encoding?
      wanted[f] = { data: data, exec: File.executable?(File.join(src, f)) }
    end
  end
  act = lambda do |kind, path, file|
    a = { action: kind, file_path: path }
    if file
      a.merge!(content: Base64.strict_encode64(file[:data]), encoding: 'base64')
      a[:execute_filemode] = true if file[:exec]
    end
    a
  end
  if rrepo.empty?
    rrepo.commit_files(root, branch_name: 'main', message: "#{msg} (#{TEMPLATES_REVISION[0, 7]})",
                             actions: wanted.sort.map { |p, f| act.call(:create, p, f) })
    rproject.change_head('main') if rproject.respond_to?(:change_head)
    log.call("seeded #{rpath} with #{wanted.size} files")
  elsif rrepo.commits('main', limit: 1000).all? { |c| c.safe_message.to_s.start_with?(msg) }
    actions = wanted.sort.filter_map do |p, f|
      blob = rrepo.blob_at('main', p)
      if blob.nil?
        act.call(:create, p, f)
      else
        blob.load_all_data!
        act.call(:update, p, f) if blob.data.b != f[:data]
      end
    end
    (rrepo.ls_files('main') - wanted.keys).each { |p| actions << act.call(:delete, p, nil) }
    if actions.empty?
      log.call("#{rpath} matches the platform repo")
    else
      rrepo.commit_files(root, branch_name: 'main', message: "#{msg} (#{TEMPLATES_REVISION[0, 7]})", actions: actions)
      log.call("updated #{rpath}: #{actions.size} files")
    end
  else
    log.call("#{rpath} has commits besides the seed; not touched")
  end
end

# Platform software templates: the platform repo's software-templates/ folder (fetched into
# TEMPLATES_SRC by seed.sh), which Developer Hub's base app-config registers.
if !TEMPLATES_SRC.to_s.empty? && Dir.exist?(TEMPLATES_SRC)
  sync_repo.call(TEMPLATES_GROUP, TEMPLATES_REPO, [TEMPLATES_SRC], 'Seed the platform software templates')
end

# Orchestrator workflows (component orchestrator-workflows): the group WORKFLOW_GROUP, and
# one repo per platform workflow (workflows/<name>/ in the platform repo, on top of the
# shared chart and Containerfile in workflows/_chart/). Pushes build and deploy them.
if !WORKFLOW_GROUP.to_s.empty?
  ensure_group.call(WORKFLOW_GROUP)
  if !WORKFLOWS_SRC.to_s.empty? && Dir.exist?(WORKFLOWS_SRC)
    chart = File.join(WORKFLOWS_SRC, '_chart')
    Dir.children(WORKFLOWS_SRC).sort.each do |name|
      dir = File.join(WORKFLOWS_SRC, name)
      next if name.start_with?('_', '.') || !File.directory?(dir)

      sync_repo.call(WORKFLOW_GROUP, name, [chart, dir], 'Seed the platform workflow')
    end
  end
end

# Token for Developer Hub (catalog discovery, scaffolder publish:gitlab, URL reading).
token = (PersonalAccessToken.find_by_token(CURRENT_TOKEN) rescue nil) unless CURRENT_TOKEN.to_s.empty?
if token&.active?
  log.call('Developer Hub token still valid')
else
  root.personal_access_tokens.where(name: 'rhdh-integration').each { |t| t.revoke! rescue nil }
  attrs = { name: 'rhdh-integration', scopes: %w[api read_repository write_repository],
            expires_at: 364.days.from_now.to_date }
  pat = begin
    root.personal_access_tokens.create!(org_id ? attrs.merge(organization_id: org_id) : attrs)
  rescue ActiveModel::UnknownAttributeError, ActiveRecord::UnknownAttributeError
    root.personal_access_tokens.create!(attrs)
  end
  puts "RHDH_GITLAB_TOKEN=#{pat.token}"
  log.call('created a new Developer Hub token')
end
