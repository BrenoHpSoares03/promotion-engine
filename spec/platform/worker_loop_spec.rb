require "rails_helper"

RSpec.describe WorkerLoop do
  subject(:worker) { described_class.new("test", pause: 0.01) }

  it "goes on after the database comes back, and finishes the current step before it stops" do
    steps = []
    worker.run do
      steps << steps.size
      raise ActiveRecord::ConnectionNotEstablished if steps.size == 1

      worker.stop if steps.size == 3
      steps.size == 2 ? 0 : 1
    end

    expect(steps).to eq([ 0, 1, 2 ])
  end

  it "stops when the process is told to" do
    pid = fork do
      described_class.new("test").stop_on_signals.run { 0 }
      exit!(7)
    end
    sleep 0.5
    Process.kill("TERM", pid)

    expect(Process.wait2(pid).last.exitstatus).to eq(7)
  end
end
