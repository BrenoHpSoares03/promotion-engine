# Each thread uses one connection to PostgreSQL. WEB_CONCURRENCY sets the number of processes.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
threads threads_count, threads_count
port ENV.fetch("PORT", 3000)
plugin :tmp_restart

if ENV["METRICS_DIR"]
  require "fileutils"
  # Numbers of the processes that ran before would be added to the new ones.
  FileUtils.rm_rf(Dir["#{ENV["METRICS_DIR"]}/*"])
  FileUtils.mkdir_p(ENV["METRICS_DIR"])
  after_booted { Metrics.serve }
end
