require "rails_helper"

RSpec.describe "Imports" do
  let(:tmp) { Pathname.new(Dir.mktmpdir) }

  after { FileUtils.rm_rf(tmp) }

  describe "GET /imports" do
    it "lists recent import runs" do
      create(:import_run, :succeeded, filename: "export.zip")
      create(:import_run, :failed, filename: "notes.xml", origin: "drop_folder")

      get imports_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("export.zip", "notes.xml", "Drop folder", "Succeeded", "Failed")
    end

    it "says when there is nothing yet" do
      get imports_path

      expect(response.body).to include("No imports yet.")
    end
  end

  describe "GET /imports/new" do
    it "shows the upload form" do
      get new_import_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('type="file"', 'name="import_run[file]"')
    end
  end

  describe "POST /imports" do
    it "stores an uploaded export.xml, queues the import and shows the run" do
      upload = fixture_file_upload("apple_health/export.xml", "application/xml")

      expect {
        post imports_path, params: { import_run: { file: upload } }
      }.to change(ImportRun, :count).by(1)

      run = ImportRun.last
      expect(run).to have_attributes(source: "apple_health", origin: "upload", status: "pending", filename: "export.xml")
      expect(run.file).to be_attached
      expect(AppleHealth::ImportJob).to have_been_enqueued.with(run.id)
      expect(response).to redirect_to(import_path(run))
    end

    it "accepts the Health app's export.zip" do
      zip = build_apple_health_zip(tmp.join("export.zip"))

      post imports_path, params: { import_run: { file: Rack::Test::UploadedFile.new(zip.to_s, "application/zip") } }

      expect(ImportRun.last).to have_attributes(filename: "export.zip")
      expect(response).to redirect_to(import_path(ImportRun.last))
    end

    it "rejects other file types" do
      path = tmp.join("notes.txt").tap { |p| p.write("<HealthData/>") }

      expect {
        post imports_path, params: { import_run: { file: Rack::Test::UploadedFile.new(path.to_s, "text/plain") } }
      }.not_to change(ImportRun, :count)

      expect(response).to have_http_status(422)
      expect(response.body).to include("Only .xml and .zip files can be imported.")
      expect(AppleHealth::ImportJob).not_to have_been_enqueued
    end

    it "rejects an .xml file that is not actually XML" do
      path = tmp.join("export.xml").tap { |p| p.write("definitely not xml") }

      post imports_path, params: { import_run: { file: Rack::Test::UploadedFile.new(path.to_s, "application/xml") } }

      expect(response).to have_http_status(422)
      expect(response.body).to include("doesn&#39;t look like an Apple Health export")
    end

    it "asks for a file when none was chosen" do
      expect { post imports_path, params: {} }.not_to change(ImportRun, :count)

      expect(response).to have_http_status(422)
      expect(response.body).to include("Choose an export.xml or export.zip file")
    end
  end

  describe "GET /imports/:id" do
    it "refreshes itself while the import is pending or running" do
      run = create(:import_run, :running)

      get import_path(run)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('http-equiv="refresh"', "Running")
    end

    it "shows the counts once the import has finished, and stops refreshing" do
      run = create(:import_run, :succeeded, records_seen: 1_234_567)

      get import_path(run)

      expect(response.body).to include("1,234,567", "Succeeded")
      expect(response.body).not_to include('http-equiv="refresh"')
    end

    it "shows why an import failed" do
      run = create(:import_run, :failed)

      get import_path(run)

      expect(response.body).to include("This file is not an Apple Health export.xml or export.zip")
    end
  end
end
