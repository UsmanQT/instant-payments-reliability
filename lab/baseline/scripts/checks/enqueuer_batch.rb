# Added in this repository. Check for docs/ARCHITECTURE.md, finding F1.
#
# Stages more jobs than one enqueuer batch (1000) holds, runs one enqueuer
# pass, and counts jobs that were deleted without being enqueued.
#
# Run from lab/baseline/, with the stack's own enqueuer stopped so it does not
# drain the same jobs:
#   docker compose stop enqueuer
#   docker compose run --rm --build setup bundle exec ruby scripts/checks/enqueuer_batch.rb
#
# Deletes every row in staged_jobs of the development database.

require_relative "../../enqueuer"

STAGED = 1500

StagedJob.dataset.delete
STAGED.times do |i|
  StagedJob.insert(job_name: "send_ride_receipt", job_args: Sequel.pg_jsonb({ n: i }))
end

# Silence the enqueuer's per-job log lines.
stdout = $stdout
$stdout = File.open(File::NULL, "w")
enqueued = Enqueuer.new.run_once
$stdout = stdout

remaining = StagedJob.count
lost = STAGED - enqueued - remaining
puts "staged=#{STAGED} enqueued=#{enqueued} remaining=#{remaining} lost=#{lost}"
puts(lost.zero? ? "no jobs lost" : "#{lost} jobs were deleted without being enqueued")
