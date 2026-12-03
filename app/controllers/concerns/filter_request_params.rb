module FilterRequestParams
  extend ActiveSupport::Concern

  private

  def contact_filter_params
    permitted_filter_params
  end

  def contact_export_filter_params
    permitted = params.permit(:label)
    {
      payload: permitted_filter_params[:payload],
      label: permitted[:label]
    }
  end

  def conversation_filter_params
    params.permit(:page).merge(payload: permitted_filter_params[:payload])
  end

  def permitted_filter_params
    params.permit(
      payload: [
        :attribute_key, :filter_operator, :query_operator, :attribute_model, :custom_attribute_type, :values,
        { values: [] }
      ]
    )
  end
end
