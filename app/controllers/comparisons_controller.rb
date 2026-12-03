class ComparisonsController < ApplicationController
  def show
    entry = Comparisons::Catalog.find(params[:metric])
    raise ActionController::RoutingError, "Unknown metric #{params[:metric].inspect}" unless entry

    @period = Comparisons::Period.from_param(params[:range])
    @report = Comparisons::Report.new(entry, @period)
  end
end
