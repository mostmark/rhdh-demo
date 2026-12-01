import { NgModule } from '@angular/core';
import { BrowserModule } from '@angular/platform-browser';

import { AppRoutingModule } from './app-routing.module';
import { AppComponent } from './app.component';
import {LeafletModule} from '@bluehalo/ngx-leaflet';
import { LeafletMarkerClusterModule } from '@bluehalo/ngx-leaflet-markercluster';
import { provideHttpClient, withInterceptorsFromDi, withXhr } from '@angular/common/http';
import { PoiMapComponent } from './components/poi-map/poi-map.component';

@NgModule({ declarations: [
        AppComponent,
        PoiMapComponent,
    ],
    bootstrap: [AppComponent], imports: [BrowserModule,
        AppRoutingModule,
        LeafletModule,
        LeafletMarkerClusterModule], providers: [provideHttpClient(withXhr(), withInterceptorsFromDi())] })
export class AppModule { }
