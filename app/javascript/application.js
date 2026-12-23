import "@hotwired/turbo-rails"
import { Application } from "@hotwired/stimulus"
import OfferController from "controllers/offer_controller"
import RefreshController from "controllers/refresh_controller"

const application = Application.start()
application.register("offer", OfferController)
application.register("refresh", RefreshController)
