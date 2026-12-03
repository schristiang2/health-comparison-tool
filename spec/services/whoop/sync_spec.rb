require "rails_helper"

RSpec.describe Whoop::Sync do
  let(:now) { Time.zone.parse("2026-12-01 12:00") }
  let(:connection) { create(:connection) }
  let(:client) { Whoop::Client.new(connection, sleeper: ->(_seconds) { }) }

  def sync
    described_class.call(connection, client: client, now: now)
  end

  before { stub_whoop_collections }

  it "imports every scored record and records the run" do
    run = sync

    expect(run.reload).to have_attributes(
      source: "whoop", origin: "api_sync", status: "succeeded",
      records_seen: 12, records_imported: 7, records_skipped: 5
    )
    expect(SleepSession.count).to eq(2)
    expect(Workout.count).to eq(2)
    expect(MetricSample.group(:metric).count).to eq(
      "recovery_score" => 1, "resting_heart_rate" => 1, "hrv_rmssd" => 1, "oxygen_saturation" => 1,
      "respiratory_rate" => 2, "day_strain" => 2, "steps" => 1
    )
    expect(connection.reload.last_synced_at).to eq(now)
  end

  it "timestamps recoveries with the wake time of their sleep" do
    sync

    expect(MetricSample.for_metric("recovery_score").sole.start_at).to eq(Time.zone.parse("2026-11-20T11:20:00Z"))
  end

  it "does not duplicate anything when the same data is synced again" do
    sync
    expect { sync }.not_to change { [ MetricSample.count, SleepSession.count, Workout.count ] }
    expect(ImportRun.count).to eq(2)
  end

  it "looks back 90 days on the first sync" do
    sync

    expect(a_request(:get, whoop_url("v2/recovery"))
      .with(query: hash_including("start" => "2026-09-02T16:00:00.000Z", "end" => "2026-12-01T17:00:00.000Z")))
      .to have_been_made
  end

  it "re-reads 3 days before the last sync to catch late-scored data" do
    connection.update!(last_synced_at: Time.zone.parse("2026-11-30 12:00"))

    sync

    %w[v2/activity/sleep v2/recovery v2/cycle v2/activity/workout].each do |path|
      expect(a_request(:get, whoop_url(path)).with(query: hash_including("start" => "2026-11-27T17:00:00.000Z")))
        .to have_been_made
    end
  end

  it "marks the run failed, keeps the error on the connection and re-raises" do
    stub_request(:get, whoop_url("v2/cycle")).with(query: hash_including({})).to_return(status: 500)

    expect { sync }.to raise_error(Whoop::Client::Error)
    expect(ImportRun.sole).to have_attributes(status: "failed", error_message: /HTTP 500/)
    expect(connection.reload).to have_attributes(last_synced_at: nil, last_error: /HTTP 500/)
  end
end
