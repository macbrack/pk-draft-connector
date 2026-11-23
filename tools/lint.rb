# Syntax-checks every Ruby file in the repo, and the built game scripts. Usage: ruby tools/lint.rb
require 'open3'
require 'tmpdir'
require_relative 'build'
root = File.expand_path('..', __dir__)
Dir.mktmpdir do |out|
  built = GAMES.map { |game, spec| File.join(build(game, spec, out, 'lint'), spec[:script]) }
  files = Dir[File.join(root, '{core,games,tests,tools}', '**', '*.rb')].sort + built
  bad = files.map { |f| Thread.new { o, st = Open3.capture2e(RbConfig.ruby, '-c', f); st.success? ? nil : o } }
             .map(&:value).compact
  bad.each { |b| puts b }
  puts bad.empty? ? "lint: #{files.size} files OK" : "lint: #{bad.size} file(s) failed"
  exit(bad.empty? ? 0 : 1)
end
