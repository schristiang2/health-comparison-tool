require "rails_helper"

RSpec.describe GoogleHealth::SyncWindow do
  let(:now) { Time.zone.local(2026, 12, 1, 12, 0) }

  it "looks back 90 days on the first sync" do
    window = described_class.for(Connection.new(last_synced_at: nil), now:)

    expect(window.starts_at).to eq(now - 90.days)
    expect(window.start_date).to eq(Date.new(2026, 9, 2))
    expect(window.end_date).to eq(Date.new(2026, 12, 2))
  end

  it "overlaps the last sync by 3 days" do
    window = described_class.for(Connection.new(last_synced_at: now - 1.day), now:)

    expect(window.starts_at).to eq(now - 4.days)
  end

  it "splits the dates into chunks no longer than the API allows" do
    window = described_class.new(starts_at: Time.zone.local(2026, 11, 1), ends_at: Time.zone.local(2026, 11, 30, 9))

    expect(window.date_chunks(14)).to eq([
      [ Date.new(2026, 11, 1), Date.new(2026, 11, 15) ],
      [ Date.new(2026, 11, 15), Date.new(2026, 11, 29) ],
      [ Date.new(2026, 11, 29), Date.new(2026, 12, 1) ]
    ])
  end
end
