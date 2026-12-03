# Upload an Apple Health export.xml / export.zip and follow its import.
class ImportsController < ApplicationController
  ALLOWED_EXTENSIONS = AppleHealth::DropFolder::EXTENSIONS
  REFRESH_SECONDS = 3

  def index
    @import_runs = ImportRun.recent.limit(50)
  end

  def show
    @import_run = ImportRun.find(params[:id])
  end

  def new
  end

  def create
    upload = params.dig(:import_run, :file)

    if (@error = upload_error(upload))
      render :new, status: :unprocessable_content
    else
      import_run = ImportRun.create!(source: AppleHealth::Importer::SOURCE, origin: "upload",
                                     filename: upload.original_filename, file: upload)
      AppleHealth::ImportJob.perform_later(import_run.id)
      redirect_to import_path(import_run), notice: "Import queued. This page updates until it finishes."
    end
  end

  private

  def upload_error(upload)
    if !upload.respond_to?(:original_filename)
      "Choose an export.xml or export.zip file to upload."
    elsif !ALLOWED_EXTENSIONS.include?(File.extname(upload.original_filename).downcase)
      "Only .xml and .zip files can be imported."
    elsif AppleHealth::ExportReader.format_of(upload).nil?
      "That file doesn't look like an Apple Health export."
    end
  end
end
